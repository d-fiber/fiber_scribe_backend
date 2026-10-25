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

import 'package:engine/kit.dart';
import 'package:engine/services.dart';
import 'package:scribe/src/clients/postgres/connection/target_session.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/process/config/kit_address.dart';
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
/// host the last one opened on, as the pool of `scribe/core/services` says
/// (`.claude/scribe/core/services.md`, « Postgres »); with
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
/// address.maxConnections; // 20
/// address.transactionPooler; // false
/// ```
final class DatabaseUrl {
  /// An address made of its parsed parts, built only by [DatabaseUrl.parse].
  DatabaseUrl._({
    required this.endpoints,
    required this.database,
    required this.user,
    required this.password,
    required this.target,
    required this.encryption,
    required this.certificateAuthority,
    required this.maxConnections,
    required this.connectTimeout,
    required this.queryTimeout,
    required this.application,
    required this.onOpen,
    required this.schema,
    required this.slowQuery,
    required this.transactionPooler,
    required this.localSettings,
  });

  /// The address in [raw], trusting only [certificateAuthority] when given.
  ///
  /// [variable] is the name errors give, `DATABASE_URL` unless [raw] comes
  /// from `DATABASE_READ_URL` or `DATABASE_DIRECT_URL`, and [application] is
  /// the `application_name` Postgres shows in `pg_stat_activity`.
  ///
  /// The kit reads the address, so that a server in any language accepts
  /// and refuses the same ones; this builds the pool from what it reads.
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
  /// ).maxConnections; // 3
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
    final address = configuredAddress(
      () => readDatabaseAddress(
        raw,
        variable: variable,
        certificateAuthority: certificateAuthority != null,
        sharedBy: sharedBy,
      ),
    );
    final queryTimeout = address.queryTimeout.inMilliseconds;
    final lockTimeout = address.lockTimeout.inMilliseconds;
    final idleTimeout = address.idleTransactionTimeout.inMilliseconds;
    final schema = address.schema;
    final transactionPooler = address.transactionPooler;
    final localSettings = <(String, String)>[
      ('statement_timeout', '$queryTimeout'),
      ('lock_timeout', '$lockTimeout'),
      ('idle_in_transaction_session_timeout', '$idleTimeout'),
      ('TimeZone', 'UTC'),
      if (schema != null) ('search_path', SqlIdentifier.quote(schema)),
    ];
    if (certificateAuthority != null) {
      trustingPem(certificateAuthority, variable: 'DATABASE_CA_CERT');
    }
    return DatabaseUrl._(
      endpoints: List.unmodifiable([
        for (final host in address.hosts)
          (host: host.name, port: host.port, socket: host.socket),
      ]),
      database: address.database,
      user: address.user ?? '',
      password: address.password,
      target: TargetSession.parse(address.targetSession, variable: variable),
      encryption: switch (address.sslMode) {
        'disable' => PostgresEncryption.disable,
        'require' => PostgresEncryption.require,
        _ => PostgresEncryption.verifyFull,
      },
      certificateAuthority: certificateAuthority,
      maxConnections: address.pool,
      connectTimeout: address.connectTimeout,
      queryTimeout: address.queryTimeout,
      application: application,
      onOpen: transactionPooler
          ? null
          : [
              'SET statement_timeout = $queryTimeout',
              'SET lock_timeout = $lockTimeout',
              'SET idle_in_transaction_session_timeout = $idleTimeout',
              "SET TIME ZONE 'UTC'",
              if (schema != null)
                'SET search_path TO ${SqlIdentifier.quote(schema)}',
            ].join('; '),
      schema: schema,
      slowQuery: address.slowQuery,
      transactionPooler: transactionPooler,
      localSettings: transactionPooler ? localSettings : const [],
    );
  }

  /// A pool on this address, none of whose connections is opened yet.
  PostgresPoolHandle openPool() => PostgresPoolHandle(
    endpoints: endpoints,
    database: database,
    user: user,
    password: password,
    encryption: encryption,
    certificateAuthority: certificateAuthority,
    maxConnections: maxConnections,
    connectTimeout: connectTimeout,
    queryTimeout: queryTimeout,
    application: application,
    target: PostgresTarget.values[target.index],
    onOpen: onOpen,
  );

  /// The hosts of the database in the order connections try them; the
  /// host of a Unix socket is the path of its file.
  final List<PostgresEndpoint> endpoints;

  /// The database every host serves.
  final String database;

  /// The user that connects, empty when the address names none, which
  /// Postgres then refuses.
  final String user;

  /// The password of [user], or null.
  final String? password;

  /// The kind of session a connection needs, `target_session_attrs`.
  final TargetSession target;

  /// How each connection is protected, from `sslmode`.
  final PostgresEncryption encryption;

  /// The PEM certificate trusted alone, `DATABASE_CA_CERT`, or null for
  /// the authorities of the system.
  final String? certificateAuthority;

  /// The most connections this pool holds, `pool` divided among the
  /// isolates of the process.
  final int maxConnections;

  /// The longest a connection may take to open.
  final Duration connectTimeout;

  /// The longest a query may run, in Dart and in Postgres.
  final Duration queryTimeout;

  /// The `application_name` Postgres shows in `pg_stat_activity`.
  final String application;

  /// The statements each new connection runs once open: the three limits,
  /// the time zone of UTC and the schema; null behind a pooler in
  /// transaction mode, where [localSettings] carry them.
  final String? onOpen;

  /// The hosts of [endpoints] as an error or a log line names them, each
  /// with its port, `db1:5432, db2:5432`; no password is in it.
  String get hosts => [
    for (final endpoint in endpoints)
      if (endpoint.socket)
        endpoint.host
      else
        '${endpoint.host}:${endpoint.port}',
  ].join(', ');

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
}
