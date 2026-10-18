// Copyright (C) 2026 Fiber
//
// All rights reserved. This script, including its code and logic, is the
// exclusive property of Fiber. Redistribution, reproduction,
// or modification of any part of this script is strictly prohibited
// without prior written permission from Fiber.
//
// Conditions of use:
// - The code may not be copied, duplicated, or used, in whole or in part,
//   for any purpose without explicit authorization.
// - Redistribution of this code, with or without modification, is not
//   permitted unless expressly agreed upon by Fiber.
// - The name "Fiber" and any associated branding, logos, or
//   trademarks may not be used to endorse or promote derived products
//   or services without prior written approval.
//
// Disclaimer:
// THIS SCRIPT AND ITS CODE ARE PROVIDED "AS IS" WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE, OR NON-INFRINGEMENT. IN NO EVENT SHALL
// Fiber BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING BUT NOT LIMITED TO LOSS OF USE,
// DATA, PROFITS, OR BUSINESS INTERRUPTION) ARISING OUT OF OR RELATED TO THE USE
// OR INABILITY TO USE THIS SCRIPT, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// Unauthorized copying or reproduction of this script, in whole or in part,
// is a violation of applicable intellectual property laws and will result
// in legal action.

import 'dart:math' as math;

import 'package:postgres/postgres.dart' as pg;
import 'package:scribe/src/clients/postgres/connection/target_session.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/process/config/service_address.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The address of the database, read from `DATABASE_URL`.
///
/// Every setting of the connection lives in one URL, so that a project
/// moves from a VPS to Cloud SQL or RDS by changing a string, not code. Read
/// once here, each parameter is bounded and refused when out of range, so a
/// mistyped value stops the server at start instead of a pool of a thousand
/// connections or a query without a timeout.
///
/// An address holds the endpoint, the pool settings and the parameters
/// below. Every error is a [ConfigurationError] naming the variable, never
/// quoting the address, which holds a password.
///
/// | Parameter | Default | Effect |
/// | --- | --- | --- |
/// | `sslmode` | `verify-full` | `disable`, `require` or `verify-full` |
/// | `pool` | `10` | connections held by this process, 2 to 100, divided among its isolates |
/// | `query_timeout_ms` | `30000` | longest a query may run, in Dart and in Postgres |
/// | `lock_timeout_ms` | `10000` | longest a statement waits for a lock |
/// | `idle_transaction_timeout_ms` | `60000` | longest a transaction may wait between two statements |
/// | `connect_timeout_ms` | `10000` | longest a connection may take to open |
/// | `slow_query_ms` | `500` | a statement past it is written to the journal |
/// | `pooler` | `none` | `transaction` behind PgBouncer or another pooler in transaction mode |
/// | `schema` | none | the schema every connection works in |
/// | `host` | none | the hosts, in place of those before the database name; a Unix socket directory |
/// | `port` | `5432` | the port of a host that writes none, and of each Unix socket |
/// | `target_session_attrs` | `any` | the kind of session a connection needs, as [TargetSession] reads it |
///
/// The three limits are set in Postgres on each connection, or on each
/// transaction behind a pooler in transaction mode, so a query that Dart
/// stops waiting for is also stopped in the database, instead of holding a
/// connection, a lock or a snapshot until it ends.
///
/// TLS with certificate checks is the default: a managed database is reached
/// over a network, and an unchecked certificate lets anyone in between read
/// the traffic. `sslmode=disable` is written explicitly for a database on
/// the same private network, such as the container of a VPS.
/// `sslmode=require` encrypts without checking the certificate, as libpq
/// does: it stops a passive listener, not a peer that answers in the
/// database's place, so it only suits a network the project trusts.
///
/// An address may name several hosts, `postgres://app@db1:5432,db2:5432/main`,
/// as libpq reads it: a primary and its standby, or the replicas behind a
/// read address. They share the user, the password, the database and every
/// parameter, and are tried in their order, each new connection on the
/// host the last one opened on, as `FailoverPool` says; with
/// `target_session_attrs=read-write`, a host that refuses writes is passed
/// like a host that is down.
///
/// A host that starts with a slash is the directory of a Unix socket, as
/// libpq reads it, such as the one the Cloud SQL connector opens on Cloud
/// Run: `postgres://app:secret@/main?host=/cloudsql/project:region:instance`.
/// The traffic of a socket stays on the machine, so it takes no TLS, and
/// an `sslmode` other than `disable` is refused there.
///
/// Cloud SQL and RDS sign their certificates with an authority of their own,
/// which the system does not trust. Its PEM, given as `certificateAuthority`
/// (`DATABASE_CA_CERT`), becomes the only authority trusted, and the
/// certificate is still checked in full.
///
/// `Postgres.open` parses it, and a test reads what it gives:
///
/// ```dart
/// final address = DatabaseUrl.parse(
///   'postgres://app:secret@db:5432/backend?sslmode=disable&pool=20',
/// );
/// address.settings.maxConnectionCount; // 20
/// address.transactionPooler; // false
/// ```
final class DatabaseUrl {
  /// An address made of its parsed parts, built only by [DatabaseUrl.parse].
  DatabaseUrl._(
    this.endpoints,
    this.target,
    this.settings,
    this.schema,
    this.slowQuery, {
    required this.transactionPooler,
    required this.localSettings,
  });

  /// The address in [raw], trusting only [certificateAuthority] when given.
  ///
  /// [variable] is the name errors give, `DATABASE_URL` unless [raw] comes
  /// from `DATABASE_READ_URL` or `DATABASE_DIRECT_URL`, and [application] is
  /// the `application_name` Postgres shows in `pg_stat_activity`.
  ///
  /// [sharedBy] is the number of isolates of the process that each open a
  /// pool on this address, as a production server of several isolates
  /// does: the `pool` is divided among them, rounded up and at least two
  /// each, so the process holds about `pool` connections whatever its
  /// number of isolates, instead of `pool` per isolate.
  ///
  /// ```dart
  /// DatabaseUrl.parse(
  ///   'postgres://app:secret@db:5432/backend?sslmode=disable&pool=20',
  ///   sharedBy: 8,
  /// ).settings.maxConnectionCount; // 3
  /// ```
  ///
  /// Throws a [ConfigurationError] naming [variable] when it is not a
  /// usable Postgres address, and naming `DATABASE_CA_CERT` when
  /// [certificateAuthority] is not a PEM certificate or comes with an
  /// `sslmode` other than `verify-full`. The message never quotes the
  /// address, which holds a password.
  factory DatabaseUrl.parse(
    String raw, {
    String? certificateAuthority,
    String variable = 'DATABASE_URL',
    String application = 'backend',
    int sharedBy = 1,
  }) {
    final (uri, hostList) = _split(raw, variable);
    if (uri.scheme != 'postgres' && uri.scheme != 'postgresql') {
      throw ConfigurationError.unsupportedScheme(
        variable,
        'postgres:// or postgresql://',
      );
    }
    final database = uri.pathSegments.isEmpty ? '' : uri.pathSegments.first;
    final query = uri.queryParameters;
    final address = ServiceAddress(uri);
    final hosts = _hosts(
      _hostText(hostList, query['host'], variable),
      address.boundedParameter(variable, 'port', 5432, min: 1, max: 65535),
      variable,
    );
    if (database.isEmpty) {
      throw ConfigurationError.invalid(
        variable,
        'an address with a host and a database name',
      );
    }
    final credentials = address.credentials;
    final schema = query['schema'];
    if (schema != null && !SqlIdentifier.isValid(schema)) {
      throw ConfigurationError.invalid(
        variable,
        'a schema that is an identifier',
      );
    }
    final queryTimeout = address.boundedParameter(
      variable,
      'query_timeout_ms',
      30000,
      min: 100,
      max: 600000,
    );
    final lockTimeout = address.boundedParameter(
      variable,
      'lock_timeout_ms',
      10000,
      min: 100,
      max: 600000,
    );
    final idleTimeout = address.boundedParameter(
      variable,
      'idle_transaction_timeout_ms',
      60000,
      min: 1000,
      max: 3600000,
    );
    final transactionPooler = switch (query['pooler']) {
      null || 'none' => false,
      'transaction' => true,
      _ => throw ConfigurationError.invalid(
        variable,
        'a pooler that is none or transaction',
      ),
    };
    final localSettings = <(String, String)>[
      ('statement_timeout', '$queryTimeout'),
      ('lock_timeout', '$lockTimeout'),
      ('idle_in_transaction_session_timeout', '$idleTimeout'),
      if (schema != null) ('search_path', SqlIdentifier.quote(schema)),
    ];
    final sslMode = hosts.first.socket
        ? _socketSslMode(variable, query['sslmode'])
        : _sslMode(variable, query['sslmode']);
    if (certificateAuthority != null && sslMode != pg.SslMode.verifyFull) {
      throw ConfigurationError.invalid(
        'DATABASE_CA_CERT',
        'a certificate used with sslmode=verify-full',
      );
    }
    return DatabaseUrl._(
      List.unmodifiable([
        for (final (:host, :port, :socket) in hosts)
          pg.Endpoint(
            host: host,
            port: port,
            isUnixSocket: socket,
            database: Uri.decodeComponent(database),
            username: credentials.user,
            password: credentials.password,
          ),
      ]),
      TargetSession.parse(query['target_session_attrs'], variable: variable),
      pg.PoolSettings(
        sslMode: sslMode,
        securityContext: certificateAuthority == null
            ? null
            : trustingPem(certificateAuthority, variable: 'DATABASE_CA_CERT'),
        maxConnectionCount: _share(
          address.boundedParameter(variable, 'pool', 10, min: 2, max: 100),
          sharedBy,
        ),
        queryTimeout: Duration(milliseconds: queryTimeout),
        connectTimeout: Duration(
          milliseconds: address.boundedParameter(
            variable,
            'connect_timeout_ms',
            10000,
            min: 100,
            max: 120000,
          ),
        ),
        applicationName: application,
        timeZone: 'UTC',
        onOpen: (connection) async {
          if (transactionPooler) return;
          await connection.execute(
            'SET statement_timeout = $queryTimeout; '
            'SET lock_timeout = $lockTimeout; '
            'SET idle_in_transaction_session_timeout = $idleTimeout',
            queryMode: pg.QueryMode.simple,
          );
          if (schema != null) {
            await connection.execute(
              'SET search_path TO ${SqlIdentifier.quote(schema)}',
            );
          }
        },
      ),
      schema,
      Duration(
        milliseconds: address.boundedParameter(
          variable,
          'slow_query_ms',
          500,
          min: 1,
          max: 600000,
        ),
      ),
      transactionPooler: transactionPooler,
      localSettings: transactionPooler ? localSettings : const [],
    );
  }

  /// The connections each of [isolates] holds out of [pool]: [pool]
  /// divided among them, rounded up, and at least two, the fewest a pool
  /// of `pool` accepts.
  ///
  /// ```dart
  /// DatabaseUrl._share(10, 4); // 3
  /// DatabaseUrl._share(10, 8); // 2
  /// ```
  static int _share(int pool, int isolates) =>
      math.max(2, (pool + isolates - 1) ~/ isolates);

  /// The hosts of the database in the order connections try them, each
  /// with the database and the user that connects.
  final List<pg.Endpoint> endpoints;

  /// The kind of session a connection needs, `target_session_attrs`.
  final TargetSession target;

  /// The first host of [endpoints], the one a new pool tries first.
  pg.Endpoint get endpoint => endpoints.first;

  /// The hosts of [endpoints] as an error or a log line names them, each
  /// with its port, `db1:5432, db2:5432`; no password is in it.
  String get hosts => [
    for (final endpoint in endpoints)
      endpoint.isUnixSocket
          ? endpoint.host
          : '${endpoint.host}:${endpoint.port}',
  ].join(', ');

  /// How connections are opened and pooled.
  final pg.PoolSettings settings;

  /// The schema every connection works in, or `null` for the default.
  final String? schema;

  /// The duration past which a statement is written to the journal as a
  /// slow query.
  final Duration slowQuery;

  /// Whether the address is a pooler in transaction mode, `pooler=transaction`,
  /// which hands each transaction a server connection of its own: nothing
  /// set on a session outlives the transaction that set it.
  final bool transactionPooler;

  /// The settings each transaction sets for itself behind a pooler in
  /// transaction mode, by name, in place of the ones a connection sets when
  /// it opens; none otherwise.
  final List<(String, String)> localSettings;

  /// The address in [raw] without its hosts, and the hosts as written,
  /// `db1:5432,db2`.
  ///
  /// [Uri] reads one host and port only, so the list of hosts is cut out
  /// of the authority before the rest is parsed.
  ///
  /// Throws a [ConfigurationError] naming [variable] when [raw] is not a
  /// URL.
  static (Uri, String) _split(String raw, String variable) {
    final schemeEnd = raw.indexOf('://');
    final rest = schemeEnd < 0 ? '' : raw.substring(schemeEnd + 3);
    final authorityEnd = rest.indexOf(RegExp('[/?#]'));
    final authority = authorityEnd < 0 ? rest : rest.substring(0, authorityEnd);
    final hostsStart = authority.lastIndexOf('@') + 1;
    final uri = Uri.tryParse(
      '${raw.substring(0, schemeEnd + 3)}'
      '${authority.substring(0, hostsStart)}'
      '${authorityEnd < 0 ? '' : rest.substring(authorityEnd)}',
    );
    if (schemeEnd < 0 || uri == null) {
      throw ConfigurationError.invalid(variable, 'a postgres:// address');
    }
    return (uri, authority.substring(hostsStart));
  }

  /// The hosts an address writes, from [beforePath], the hosts between
  /// `@` and the database name, or from [parameter], its `host` parameter.
  ///
  /// The parameter is how libpq writes the directory of a Unix socket,
  /// which has slashes a host cannot hold before the path,
  /// `postgres://app@/main?host=/cloudsql/project:region:instance`.
  ///
  /// Throws a [ConfigurationError] naming [variable] when the address
  /// writes hosts in both places, or in neither.
  static String _hostText(
    String beforePath,
    String? parameter,
    String variable,
  ) {
    if (parameter != null && beforePath.isNotEmpty) {
      throw ConfigurationError.invalid(
        variable,
        'hosts written before the database name or in host=, not both',
      );
    }
    final hosts = parameter ?? beforePath;
    if (hosts.isEmpty) {
      throw ConfigurationError.invalid(
        variable,
        'an address with a host and a database name',
      );
    }
    return hosts;
  }

  /// Each of the comma-separated [hosts], with its port, [port] when it
  /// has none; an IPv6 address is written in brackets,
  /// `[2001:db8::1]:5432`.
  ///
  /// A host that starts with a slash, as it is or percent-encoded
  /// (`%2Fcloudsql%2Fproject:region:instance`), is the directory of a Unix
  /// socket, as libpq reads it: the connection opens the socket
  /// `.s.PGSQL.<port>` in it, and the directory may hold colons, so its
  /// port can only come from [port], the `port` parameter.
  ///
  /// Throws a [ConfigurationError] naming [variable] for an empty host, a
  /// host with a character no host name has, a port outside 1 to 65535, or
  /// sockets and network hosts in one address, which share no TLS mode.
  static List<_Host> _hosts(String hosts, int port, String variable) {
    final read = [
      for (final written in hosts.split(','))
        _host(written, port) ??
            (throw ConfigurationError.invalid(
              variable,
              'hosts written host:port, separated by commas',
            )),
    ];
    if (read.any((host) => host.socket != read.first.socket)) {
      throw ConfigurationError.invalid(
        variable,
        'hosts that are all Unix sockets or all network hosts',
      );
    }
    return read;
  }

  /// The host [written] says, with [port] when it writes none, or null
  /// when it is not a host.
  static _Host? _host(String written, int port) {
    if (!_percentEncoded.hasMatch(written)) return null;
    final String directory;
    try {
      directory = Uri.decodeComponent(written);
    } on FormatException {
      return null;
    }
    if (directory.startsWith('/')) {
      if (directory.contains('\x00')) return null;
      final trimmed = directory.endsWith('/')
          ? directory.substring(0, directory.length - 1)
          : directory;
      return (host: '$trimmed/.s.PGSQL.$port', port: port, socket: true);
    }
    final match = _hostPattern.firstMatch(written);
    if (match == null) return null;
    final own = match.group(3) == null ? port : int.parse(match.group(3)!);
    if (own < 1 || own > 65535) return null;
    return (host: match.group(1) ?? match.group(2)!, port: own, socket: false);
  }

  /// A text whose every `%` opens an escape of two hexadecimal digits.
  static final RegExp _percentEncoded = RegExp(r'^(?:%[0-9A-Fa-f]{2}|[^%])*$');

  /// A host name or IPv4 address, or an IPv6 address in brackets, then an
  /// optional port.
  static final RegExp _hostPattern = RegExp(
    r'^(?:\[([0-9A-Fa-f:.]+)\]|([A-Za-z0-9._-]+))(?::([0-9]{1,5}))?$',
  );

  /// The TLS mode of the `sslmode` parameter [value] of an address of
  /// Unix sockets, which is always none.
  ///
  /// A socket never leaves the machine, and Postgres refuses TLS on one,
  /// as libpq never asks for it there; the Cloud SQL connector that
  /// listens on it carries the traffic over TLS of its own.
  ///
  /// Throws a [ConfigurationError] naming [variable] for an `sslmode`
  /// other than `disable`, which could not be honoured.
  static pg.SslMode _socketSslMode(String variable, String? value) {
    if (value != null && value != 'disable') {
      throw ConfigurationError.invalid(
        variable,
        'no sslmode but disable on a Unix socket',
      );
    }
    return pg.SslMode.disable;
  }

  /// The TLS mode of the `sslmode` parameter [value], `verify-full` when
  /// absent.
  ///
  /// Throws a [ConfigurationError] naming [variable], the variable the
  /// address comes from, for any value but `disable`, `require` and
  /// `verify-full`.
  static pg.SslMode _sslMode(String variable, String? value) => switch (value) {
    null || 'verify-full' => pg.SslMode.verifyFull,
    'require' => pg.SslMode.require,
    'disable' => pg.SslMode.disable,
    _ => throw ConfigurationError.invalid(
      variable,
      'an sslmode of disable, require or verify-full',
    ),
  };
}

/// A host of an address: the name or address, or the path of a Unix
/// socket, its port, and whether it is a socket.
typedef _Host = ({String host, int port, bool socket});
