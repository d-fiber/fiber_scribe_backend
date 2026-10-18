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

import 'package:postgres/postgres.dart' as pg;
import 'package:scribe/src/clients/postgres/connection/database_url.dart';
import 'package:scribe/src/clients/postgres/connection/failover_pool.dart';

/// The settings a transaction sets with `SET LOCAL`, as pairs of name and
/// value.
typedef LocalSettings = List<(String, String)>;

/// The connection pools of an open database, opened together and closed
/// together.
///
/// A server talks to Postgres through up to three pools: the main one of
/// `DATABASE_URL`, the read replica of `DATABASE_READ_URL`, and the direct
/// connection of `DATABASE_DIRECT_URL` that keeps its session behind a
/// pooler in transaction mode. They only make sense together, so they live
/// in one value that is either fully open or absent, rather than in fields
/// that could be half set.
///
/// ```dart
/// final pools = await DatabasePools.open(DatabaseUrl.parse(url));
/// final read = pools.forRead(fromReplica: true);
/// await read.pool.execute('SELECT 1');
/// await pools.close();
/// ```
final class DatabasePools {
  /// The pools already opened.
  DatabasePools._({
    required this.main,
    required this.slowQuery,
    required LocalSettings mainSettings,
    pg.Pool<void>? replica,
    LocalSettings replicaSettings = const [],
    this.direct,
  }) : _mainSettings = mainSettings,
       _replica = replica,
       _replicaSettings = replicaSettings;

  /// Opens a pool on [address], and on [direct] and [replica] when given,
  /// each checked with `SELECT 1`.
  ///
  /// When one does not answer, those already opened are closed and a
  /// [StateError] names the hosts of the address that did not answer.
  static Future<DatabasePools> open(
    DatabaseUrl address, {
    DatabaseUrl? direct,
    DatabaseUrl? replica,
  }) async {
    final opened = <pg.Pool<void>>[];
    try {
      for (final each in [address, ?direct, ?replica]) {
        opened.add(await _answering(each));
      }
    } on Object {
      for (final pool in opened) {
        await pool.close(force: true);
      }
      rethrow;
    }
    return DatabasePools._(
      main: opened.first,
      direct: direct == null ? null : opened[1],
      replica: replica == null ? null : opened.last,
      mainSettings: address.localSettings,
      replicaSettings: replica?.localSettings ?? const [],
      slowQuery: address.slowQuery,
    );
  }

  /// The pool every query runs on.
  final pg.Pool<void> main;

  /// The pool on `DATABASE_DIRECT_URL`, null when [main] reaches Postgres
  /// itself.
  final pg.Pool<void>? direct;

  /// The time from which a statement writes a `slow query` warning, the
  /// `slow_query_ms` of `DATABASE_URL`.
  final Duration slowQuery;

  /// The pool on the read replica, null when there is none.
  final pg.Pool<void>? _replica;

  /// The settings of `DATABASE_URL` each transaction sets; empty when
  /// [main] keeps them on its connections.
  final LocalSettings _mainSettings;

  /// The settings of `DATABASE_READ_URL` set the same way on the replica.
  final LocalSettings _replicaSettings;

  /// The pool whose connections keep their session: [direct] behind a
  /// pooler in transaction mode, [main] otherwise.
  pg.Pool<void> get sessionPool => direct ?? main;

  /// The settings each transaction on [main] sets.
  LocalSettings get mainSettings => _mainSettings;

  /// The pool a read outside any transaction runs on, with the settings it
  /// sets: the replica when [fromReplica] and there is one, [main]
  /// otherwise.
  ({pg.Pool<void> pool, LocalSettings settings}) forRead({
    required bool fromReplica,
  }) => switch (_replica) {
    final replica? when fromReplica => (
      pool: replica,
      settings: _replicaSettings,
    ),
    _ => (pool: main, settings: _mainSettings),
  };

  /// Closes every pool, letting the queries in flight finish.
  Future<void> close() async {
    await main.close();
    await _replica?.close();
    await direct?.close();
  }

  /// A pool on [address] that answered `SELECT 1`.
  static Future<pg.Pool<void>> _answering(DatabaseUrl address) async {
    final pool = FailoverPool(
      address.endpoints,
      address.target,
      address.settings,
    );
    try {
      await pool.execute('SELECT 1');
    } on Object catch (error) {
      await pool.close(force: true);
      throw StateError(
        'The database at ${address.hosts} did not answer: $error',
      );
    }
    return pool;
  }
}
