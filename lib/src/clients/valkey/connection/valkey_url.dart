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

import 'dart:io';

import 'package:scribe/src/process/config/service_address.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The host and the port of one Valkey server, a Sentinel or a node of a
/// cluster.
typedef ValkeyNode = ({String host, int port});

/// How the servers of a [ValkeyUrl] are reached.
enum ValkeyTopology {
  /// One server at the address, `valkey://`.
  server,

  /// The master a group of Sentinels names, found again after each
  /// failover, `valkey+sentinel://`.
  sentinel,

  /// The nodes of a cluster, each owning a share of the keys,
  /// `valkey+cluster://`.
  cluster,
}

/// The address of Valkey, read from `VALKEY_URL`.
///
/// ```text
/// valkey://:password@host:6379/0?pool=4&timeout_ms=2000
/// valkeys://user:password@host:6380
/// valkey+sentinel://:password@s1:26379,s2:26379,s3:26379/0?master=main
/// valkeys+cluster://user:password@node1:6379,node2:6379
/// ```
///
/// `valkeys` opens TLS, which ElastiCache asks for in transit. `redis` and
/// `rediss` are read the same as `valkey` and `valkeys`, because a managed
/// service writes its addresses with the scheme of the protocol it speaks,
/// and the address it gives should work as it is. Memorystore
/// signs its certificates with an authority of its own, which the system
/// does not trust: its PEM, given as `certificateAuthority`
/// (`VALKEY_CA_CERT`), becomes the only authority trusted.
///
/// A self-hosted Valkey that must survive the loss of its server runs
/// under Sentinel, which promotes a replica when the master fails: the
/// `+sentinel` form lists the Sentinels, port 26379 by default, and names
/// the master they watch in `master`. A store too large for one server
/// runs as a cluster: the `+cluster` form lists some of its nodes, from
/// which the client learns the others. Each form takes TLS with `valkeys`
/// or `rediss`, towards every server it reaches.
///
/// | Parameter | Default | Effect |
/// | --- | --- | --- |
/// | `pool` | `4` | connections held by this process to each server, 1 to 64, divided among its isolates |
/// | `timeout_ms` | `2000` | longest a command may wait for its reply |
/// | `connect_timeout_ms` | `5000` | longest a connection may take to open |
/// | `master` | none | the name of the master, required by `+sentinel` |
/// | `sentinel_user`, `sentinel_password` | none | the credentials the Sentinels ask for, when they ask |
/// | `prefix` | empty | what every key of the cache, the locks and the queues starts with, at most 16 lowercase letters, digits or dashes |
///
/// Two projects, or the staging and the production of one, that share a
/// Valkey database each give their own `prefix`, so that neither reads,
/// clears nor locks a key of the other; the client itself does not read
/// it, and the capabilities built on Valkey take it from [prefix].
///
/// The database number is the path, 0 to 15, and 0 when there is none; a
/// cluster has only database 0.
///
/// Valkey reads its password from the `AUTH` command, which a `valkey://`
/// connection sends in clear text: anyone on the path between the server
/// and Valkey reads it, then reads and writes every key. A password over
/// `valkey://` is therefore accepted only towards a host that stays inside
/// the network of the server: a loopback, private or link-local address,
/// or a host name of a single label such as `valkey` or `cache`, which is
/// how Docker and a compose file name a service. Any other host takes
/// `valkeys://`. The rule holds for every host of the address, and again
/// for every server a Sentinel or a cluster names at run time.
///
/// ```dart
/// final url = ValkeyUrl.parse('valkey://:secret@127.0.0.1:56379/5?pool=2');
/// url.database; // 5
/// url.pool; // 2
/// final client = ValkeyClient(url);
/// ```
final class ValkeyUrl {
  /// An address of the given values; [ValkeyUrl.parse] and the methods
  /// that derive an address build one.
  ValkeyUrl._({
    required this.topology,
    required this.nodes,
    required this.secure,
    required this.database,
    required this.pool,
    required this.timeout,
    required this.connectTimeout,
    this.username,
    this.password,
    this.master,
    this.sentinelUsername,
    this.sentinelPassword,
    this.context,
    this.prefix = '',
  });

  /// The address in [raw], read for the variable [variable], trusting only
  /// [certificateAuthority] when given.
  ///
  /// [sharedBy] is the number of isolates of the process that each open a
  /// client on this address, as a production server of several isolates
  /// does: the `pool` is divided among them, rounded up and at least one
  /// each, so the process holds about `pool` connections whatever its
  /// number of isolates, instead of `pool` per isolate. One connection is
  /// enough for an isolate, since it pipelines every command.
  ///
  /// ```dart
  /// ValkeyUrl.parse('valkey://valkey:6379?pool=8', sharedBy: 4).pool; // 2
  /// ValkeyUrl.parse('valkey://valkey:6379', sharedBy: 16).pool; // 1
  /// ```
  ///
  /// Throws a [ConfigurationError] naming [variable] when it is not a usable
  /// Valkey address or sends a password in clear text to a host outside the
  /// network, and naming `VALKEY_CA_CERT` when [certificateAuthority] is not
  /// a PEM certificate or comes without `valkeys`. The message never quotes
  /// the address, which holds a password.
  factory ValkeyUrl.parse(
    String raw, {
    String variable = 'VALKEY_URL',
    String? certificateAuthority,
    int sharedBy = 1,
  }) {
    final separator = raw.indexOf('://');
    final kind = separator < 0 ? null : _schemes[raw.substring(0, separator)];
    if (kind == null) {
      final uri = Uri.tryParse(raw);
      if (uri == null || uri.host.isEmpty) {
        throw ConfigurationError.invalid(variable, 'a valkey:// address');
      }
      throw ConfigurationError.unsupportedScheme(
        variable,
        'valkey://, valkeys://, redis:// or rediss://, or one of them '
        'followed by +sentinel or +cluster',
      );
    }
    final (topology, secure) = kind;
    final scheme = raw.substring(0, separator);
    final rest = raw.substring(separator + 3);
    final end = rest.indexOf(RegExp('[/?#]'));
    final authority = end < 0 ? rest : rest.substring(0, end);
    final tail = end < 0 ? '' : rest.substring(end);
    final at = authority.lastIndexOf('@');
    final userInfo = authority.substring(0, at + 1);
    final hosts = authority.substring(at + 1).split(',');
    if (topology == ValkeyTopology.server && hosts.length > 1) {
      throw ConfigurationError.invalid(
        variable,
        'a single host: several hosts take +sentinel or +cluster',
      );
    }
    final defaultPort = topology == ValkeyTopology.sentinel ? 26379 : 6379;
    final nodes = [
      for (final host in hosts) _node(scheme, host, defaultPort, variable),
    ];
    final uri =
        Uri.tryParse('$scheme://$userInfo${hosts.first}$tail') ??
        (throw ConfigurationError.invalid(variable, 'a valkey:// address'));
    final database = _database(uri, topology, variable);
    final address = ServiceAddress(uri);
    final credentials = address.credentials;
    int bounded(String name, int fallback, int min, int max) =>
        address.boundedParameter(variable, name, fallback, min: min, max: max);
    final parameters = uri.queryParameters;
    final master = parameters['master'];
    if (topology == ValkeyTopology.sentinel && (master ?? '').isEmpty) {
      throw ConfigurationError.invalid(
        variable,
        'a master parameter naming the master the Sentinels watch',
      );
    }
    final sentinelPassword = parameters['sentinel_password'];
    final sendsPassword =
        credentials.password != null || sentinelPassword != null;
    if (sendsPassword && !secure && !nodes.every((n) => _isInside(n.host))) {
      throw ConfigurationError.invalid(
        variable,
        'a valkeys:// address: valkey:// sends the password in clear text, '
        'which only a loopback, private or single-label host may receive',
      );
    }
    if (certificateAuthority != null && !secure) {
      throw ConfigurationError.invalid(
        'VALKEY_CA_CERT',
        'a certificate used with a valkeys:// address',
      );
    }
    return ValkeyUrl._(
      topology: topology,
      nodes: List.unmodifiable(nodes),
      context: certificateAuthority == null
          ? null
          : trustingPem(certificateAuthority, variable: 'VALKEY_CA_CERT'),
      secure: secure,
      database: database,
      username: credentials.user,
      password: credentials.password,
      master: topology == ValkeyTopology.sentinel ? master : null,
      sentinelUsername: parameters['sentinel_user'],
      sentinelPassword: sentinelPassword,
      pool: _share(bounded('pool', 4, 1, 64), sharedBy),
      timeout: Duration(milliseconds: bounded('timeout_ms', 2000, 50, 60000)),
      connectTimeout: Duration(
        milliseconds: bounded('connect_timeout_ms', 5000, 100, 60000),
      ),
      prefix: _prefixOf(parameters, variable),
    );
  }

  /// Whether [scheme] is one of an address of Valkey, `valkey`, `redis`,
  /// their TLS forms and each of them followed by `+sentinel` or
  /// `+cluster`, so that an address read for several brokers, such as
  /// `QUEUE_URL`, hands every one of them to [ValkeyUrl.parse].
  ///
  /// ```dart
  /// ValkeyUrl.speaks('valkeys+cluster'); // true
  /// ValkeyUrl.speaks('sqs'); // false
  /// ```
  static bool speaks(String scheme) => _schemes.containsKey(scheme);

  /// The prefixes allowed: 16 lowercase letters, digits or dashes at most,
  /// the rule of the prefix of the queues, so one value suits both.
  static final RegExp _prefixRule = RegExp(r'^[a-z0-9-]{0,16}$');

  /// The `prefix` parameter of [parameters], empty when absent.
  ///
  /// Throws a [ConfigurationError] naming [variable] for a prefix
  /// [_prefixRule] refuses.
  static String _prefixOf(Map<String, String> parameters, String variable) {
    final prefix = parameters['prefix'] ?? '';
    if (!_prefixRule.hasMatch(prefix)) {
      throw ConfigurationError.invalid(
        variable,
        'a prefix of at most 16 lowercase letters, digits or dashes',
      );
    }
    return prefix;
  }

  /// The topology and whether TLS opens, for each scheme of an address of
  /// Valkey.
  static const Map<String, (ValkeyTopology, bool)> _schemes = {
    'valkey': (ValkeyTopology.server, false),
    'redis': (ValkeyTopology.server, false),
    'valkeys': (ValkeyTopology.server, true),
    'rediss': (ValkeyTopology.server, true),
    'valkey+sentinel': (ValkeyTopology.sentinel, false),
    'redis+sentinel': (ValkeyTopology.sentinel, false),
    'valkeys+sentinel': (ValkeyTopology.sentinel, true),
    'rediss+sentinel': (ValkeyTopology.sentinel, true),
    'valkey+cluster': (ValkeyTopology.cluster, false),
    'redis+cluster': (ValkeyTopology.cluster, false),
    'valkeys+cluster': (ValkeyTopology.cluster, true),
    'rediss+cluster': (ValkeyTopology.cluster, true),
  };

  /// The node written [host] in an address of [scheme], on [defaultPort]
  /// when it gives none.
  ///
  /// Throws a [ConfigurationError] naming [variable] when [host] is empty
  /// or not a host with an optional port.
  static ValkeyNode _node(
    String scheme,
    String host,
    int defaultPort,
    String variable,
  ) {
    final uri = Uri.tryParse('$scheme://$host');
    if (uri == null || uri.host.isEmpty) {
      throw ConfigurationError.invalid(variable, 'a valkey:// address');
    }
    return (host: uri.host, port: uri.hasPort ? uri.port : defaultPort);
  }

  /// The database number in the path of [uri], 0 when there is none.
  ///
  /// Throws a [ConfigurationError] naming [variable] when it is not 0 to
  /// 15, or not 0 for a cluster, which has no other database.
  static int _database(Uri uri, ValkeyTopology topology, String variable) {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final database = segments.isEmpty ? 0 : int.tryParse(segments.first);
    if (database == null || database < 0 || database > 15) {
      throw ConfigurationError.invalid(
        variable,
        'a database number from 0 to 15',
      );
    }
    if (topology == ValkeyTopology.cluster && database != 0) {
      throw ConfigurationError.invalid(
        variable,
        'no database number: a cluster has only database 0',
      );
    }
    return database;
  }

  /// The connections each of [isolates] holds out of [pool]: [pool]
  /// divided among them, rounded up, and at least one.
  ///
  /// ```dart
  /// ValkeyUrl._share(4, 3); // 2
  /// ValkeyUrl._share(4, 8); // 1
  /// ```
  static int _share(int pool, int isolates) =>
      isolates <= 1 ? pool : (pool + isolates - 1) ~/ isolates;

  /// Whether [host] stays inside the network of the server: a loopback,
  /// private or link-local address, or a name of a single label.
  ///
  /// A single label, such as `valkey`, is resolved by the resolver of a
  /// container or a compose network, never by public DNS. A name with a
  /// dot may resolve anywhere, so it is outside, even when it happens to
  /// resolve to a private address today. A label of digits, or `0x` and
  /// hexadecimal digits, is not a name either: the resolver reads
  /// `134744072` and `0x08080808` as the public address `8.8.8.8`.
  ///
  /// ```dart
  /// ValkeyUrl._isInside('10.0.0.5'); // true
  /// ValkeyUrl._isInside('valkey'); // true
  /// ValkeyUrl._isInside('cache.example.com'); // false
  /// ValkeyUrl._isInside('134744072'); // false
  /// ```
  static bool _isInside(String host) {
    final address = InternetAddress.tryParse(host);
    if (address == null) {
      return !host.contains('.') && !_numericLabel.hasMatch(host);
    }
    if (address.isLoopback || address.isLinkLocal) return true;
    final bytes = address.rawAddress;
    if (address.type == InternetAddressType.IPv6) {
      return (bytes[0] & 0xfe) == 0xfc;
    }
    return bytes[0] == 10 ||
        (bytes[0] == 172 && (bytes[1] & 0xf0) == 16) ||
        (bytes[0] == 192 && bytes[1] == 168);
  }

  /// A label the resolver reads as an address: decimal digits, or `0x` and
  /// hexadecimal digits.
  static final RegExp _numericLabel = RegExp(
    r'^(?:0x[0-9a-f]*|[0-9]+)$',
    caseSensitive: false,
  );

  /// How the servers of this address are reached.
  final ValkeyTopology topology;

  /// The hosts the address lists, in its order: the server, the Sentinels
  /// or the nodes of the cluster the client starts from. Never empty.
  final List<ValkeyNode> nodes;

  /// The host of the first of [nodes], the server itself for a
  /// [ValkeyTopology.server] address.
  String get host => nodes.first.host;

  /// The port of the first of [nodes].
  int get port => nodes.first.port;

  /// Whether every connection is encrypted with TLS.
  final bool secure;

  /// The database number, selected on each connection.
  final int database;

  /// The user, for servers with access lists, or `null`.
  final String? username;

  /// The password, or `null` for a server without one.
  final String? password;

  /// The name of the master the Sentinels watch, or null for an address
  /// that is not [ValkeyTopology.sentinel].
  final String? master;

  /// The user the Sentinels ask for, or null.
  final String? sentinelUsername;

  /// The password the Sentinels ask for, or null when they ask for none.
  final String? sentinelPassword;

  /// How many connections the client of this address holds to each
  /// server, the `pool` of the address divided among the isolates that
  /// share it.
  final int pool;

  /// The longest a command waits for its reply.
  final Duration timeout;

  /// The longest a connection takes to open.
  final Duration connectTimeout;

  /// The TLS context trusting only the given authority, or null for the
  /// authorities of the system.
  final SecurityContext? context;

  /// What every key of the cache, the locks and the queues on this address
  /// starts with, the `prefix` parameter, empty when absent.
  final String prefix;

  /// Whether a connection to [host] would send the password in clear text
  /// to a host outside the network of the server.
  ///
  /// [ValkeyUrl.parse] refuses such an address; a server a Sentinel or a
  /// cluster names at run time is checked here before the connection
  /// opens, so a Sentinel that names a host of its choosing does not
  /// receive the password in clear text.
  bool get exposesPassword => password != null && !secure && !_isInside(host);

  /// Whether [node], a server a Sentinel or a node of a cluster names at
  /// run time, may receive the credentials of this address.
  ///
  /// A cluster node answers `MOVED`, `ASK` and `CLUSTER SLOTS` with any
  /// host it likes, and a Sentinel names any master: followed blindly, a
  /// single node that lies, or that an attacker controls, sends the client
  /// with its `AUTH` to a host of its choosing, where TLS only proves that
  /// the host owns its own name. The client therefore follows a server
  /// only towards one of these:
  ///
  /// - a host the address lists;
  /// - a host inside the network of the server, the rule of
  ///   [exposesPassword]: a loopback, private or link-local address, or a
  ///   name of a single label;
  /// - a name in the domain of a name the address lists, what follows its
  ///   first label when that holds a dot, as
  ///   `node-2.cache.example.com` for `node-1.cache.example.com`, which is
  ///   how managed clusters name their nodes;
  /// - an address in the /24, or the /64 for IPv6, of an address the
  ///   address lists.
  ///
  /// ```dart
  /// final url = ValkeyUrl.parse('valkeys+cluster://node-1.cache.example.com');
  /// url.trusts((host: 'node-2.cache.example.com', port: 6379)); // true
  /// url.trusts((host: '10.0.0.7', port: 6379)); // true
  /// url.trusts((host: 'attacker.test', port: 6379)); // false
  /// ```
  bool trusts(ValkeyNode node) {
    final host = node.host.toLowerCase();
    if (_isInside(host)) return true;
    final address = InternetAddress.tryParse(host);
    return nodes.any((listed) {
      final known = listed.host.toLowerCase();
      if (known == host) return true;
      return address == null
          ? _sameDomain(known, host)
          : _sameSubnet(known, address);
    });
  }

  /// Whether [host] lies in the domain of [known], what follows the first
  /// label of [known], when [known] is a name and that domain holds at
  /// least two labels.
  ///
  /// ```dart
  /// ValkeyUrl._sameDomain('a.cache.example.com', 'b.cache.example.com'); // true
  /// ValkeyUrl._sameDomain('cache.com', 'attacker.com'); // false
  /// ```
  static bool _sameDomain(String known, String host) {
    final dot = known.indexOf('.');
    if (dot < 0 || InternetAddress.tryParse(known) != null) return false;
    final domain = known.substring(dot + 1);
    return domain.contains('.') && host.endsWith('.$domain');
  }

  /// Whether [address] lies in the /24, or the /64 for IPv6, of [known]
  /// when [known] is an address of the same family.
  ///
  /// ```dart
  /// ValkeyUrl._sameSubnet('203.0.113.4', InternetAddress('203.0.113.9')); // true
  /// ```
  static bool _sameSubnet(String known, InternetAddress address) {
    final listed = InternetAddress.tryParse(known);
    if (listed == null || listed.type != address.type) return false;
    final length = address.type == InternetAddressType.IPv6 ? 8 : 3;
    for (var index = 0; index < length; index++) {
      if (listed.rawAddress[index] != address.rawAddress[index]) return false;
    }
    return true;
  }

  /// This address with a single connection whose commands wait up to
  /// [timeout].
  ///
  /// A command that blocks, such as a read waiting for a message, holds its
  /// connection until it returns, and every command sent behind it on the
  /// same connection waits too. It gets a client of its own, built on this
  /// address.
  ValkeyUrl dedicated(Duration timeout) => _copy(pool: 1, timeout: timeout);

  /// The address of the one server [node], with the credentials, the
  /// database and the settings of this address: the master a Sentinel
  /// named, or a node of the cluster.
  ///
  /// ```dart
  /// url.at((host: '10.0.0.7', port: 6379)).topology; // ValkeyTopology.server
  /// ```
  ValkeyUrl at(ValkeyNode node) =>
      _copy(topology: ValkeyTopology.server, nodes: [node]);

  /// The address of the Sentinel [node], with the credentials the
  /// Sentinels ask for, database 0 and a single connection.
  ValkeyUrl sentinelAt(ValkeyNode node) => ValkeyUrl._(
    topology: ValkeyTopology.server,
    nodes: [node],
    secure: secure,
    database: 0,
    username: sentinelUsername,
    password: sentinelPassword,
    pool: 1,
    timeout: timeout,
    connectTimeout: connectTimeout,
    context: context,
  );

  /// This address with the given values in place of its own.
  ValkeyUrl _copy({
    ValkeyTopology? topology,
    List<ValkeyNode>? nodes,
    int? pool,
    Duration? timeout,
  }) => ValkeyUrl._(
    topology: topology ?? this.topology,
    nodes: nodes ?? this.nodes,
    secure: secure,
    database: database,
    username: username,
    password: password,
    master: master,
    sentinelUsername: sentinelUsername,
    sentinelPassword: sentinelPassword,
    pool: pool ?? this.pool,
    timeout: timeout ?? this.timeout,
    connectTimeout: connectTimeout,
    context: context,
    prefix: prefix,
  );
}
