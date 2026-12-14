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

import 'package:engine/kit.dart' show sqlVerb;
import 'package:engine/services.dart';
import 'package:meta/meta.dart';

import '../../../process/logging/logger.dart';
import '../../../types/errors/programming_error.dart';
import '../../../types/scope/caller.dart';
import '../../../types/scope/request_scope.dart';
import '../../../types/scope/system.dart';
import '../connection/database_session.dart';
import '../connection/transaction.dart';
import '../protection/owner/row_scope.dart';
import '../sql/raw/row.dart';
import 'open_pools.dart';

/// The logger of the package, whose lines carry the scope `database`.
const Logger _log = Logger('database');

/// How a statement reaches Postgres: on the transaction of the current zone
/// or on a pool, under the settings of its row-level security, timed, and
/// journaled when it steps past the owner filter.
///
/// `Postgres` offers these to the tables and to the project; they live here
/// so that the facade keeps what a project reads, and the way each
/// statement travels is written once.
///
/// ```dart
/// final answer = await DatabaseStatements.execute(sql, parameters, scope: scope);
/// ```
@internal
abstract final class DatabaseStatements {
  /// The time from which a statement writes a `slow query` warning when no
  /// database is open to say otherwise.
  static const Duration _defaultSlowQuery = Duration(milliseconds: 500);

  /// The session queries run on: the transaction of the current zone,
  /// whose statements run in its order and without settings, or the pool
  /// outside any.
  ///
  /// Throws a [BindingError] before `Postgres.open`.
  static DatabaseSession get session => ZoneTransaction.current?.session ?? OpenPools.require().main;

  /// Runs [statement], the SQL [sql] on [table] or raw when null, and
  /// accounts for its time.
  ///
  /// The request it serves counts it in its tallies, `db_queries` and
  /// `db_ms`, which its access line carries; a statement slower than
  /// `slow_query_ms` writes a `slow query` warning, with the SQL, whose
  /// values are parameters and never in the text.
  static Future<R> measured<R>(
    String? table,
    String sql,
    Future<R> Function() statement,
  ) async {
    final watch = Stopwatch()..start();
    try {
      return await statement();
    } finally {
      final elapsed = watch.elapsed;
      final scope = RequestScope.current;
      scope?.tally('db_queries', 1);
      scope?.tally('db_ms', elapsed.inMicroseconds / 1000);
      if (elapsed >= (OpenPools.current?.slowQuery ?? _defaultSlowQuery)) {
        _log.warning(
          'slow query',
          fields: {
            'table': ?table,
            'verb': verbOf(sql),
            'duration_ms': elapsed.inMicroseconds / 1000,
            'sql': sql.length <= 512 ? sql : '${sql.substring(0, 512)}...',
          },
        );
      }
    }
  }

  /// The verb of [sql] in capitals, such as `SELECT`, past its comments and
  /// common table expressions, or null when [sql] holds no word; it names
  /// a statement in the journal without its text. `engine_kit` lexes it.
  static String? verbOf(String sql) => sqlVerb(sql).verb;

  /// Writes to the journal that [system] stepped past the owner filter, on
  /// [table] or through raw SQL when null, with the verb of [sql].
  ///
  /// The line names the origin of the proof, the request it served and the
  /// account behind it when there is one, so that what read or wrote past
  /// the filter can be told afterwards.
  static void recordBypass(System system, String? table, String sql) {
    final scope = RequestScope.current;
    _log.info(
      'owner filter bypassed',
      fields: {
        'origin': system.origin,
        'table': ?table,
        'verb': verbOf(sql),
        'request_id': ?scope?.requestId,
        if (scope?.caller case AuthenticatedCaller(:final id)) 'account': id,
      },
    );
  }

  /// Runs [sql] with [parameters] under the row-level security [scope].
  ///
  /// The scope is set for the transaction only, `set_config(..., true)`, so
  /// that it never outlives the statement on a connection the pool hands to
  /// the next request. Outside a transaction one is opened for the two, from
  /// the replica when [fromReplica] and one is open: `BEGIN` and the scope
  /// leave just before the statement and `COMMIT` just after it, all in one
  /// round trip ([ZoneTransaction.once]).
  /// Inside the transaction of the current zone, [sql] runs right after its
  /// scope is set, never after the scope of a statement started at the same
  /// time, and the scope is sent only when the statement before ran under
  /// another one ([ZoneTransaction.statement]).
  ///
  /// [trusted] is false for raw SQL, which may change the settings itself,
  /// so that the next statement sets its scope again, and whose columns
  /// may be of any type, so that it is described before it runs
  /// (`PostgresPoolHandle.execute`). [types] gives the type of a parameter
  /// by its number, the type Postgres infers past it.
  static Future<PostgresAnswer> execute(
    String sql,
    List<Object?> parameters, {
    required RowScope scope,
    List<int> types = const [],
    bool fromReplica = false,
    bool trusted = true,
  }) {
    final transaction = ZoneTransaction.current;
    if (transaction != null) {
      return transaction.statement(
        scope.settings,
        (session) => session.execute(
          sql,
          parameters: parameters,
          types: types,
          describe: !trusted,
        ),
        trusted: trusted,
      );
    }
    final read = OpenPools.require().forRead(fromReplica: fromReplica);
    return ZoneTransaction.once(
          read.pool,
          [...read.settings, ...scope.settings],
          (session) => session.execute(
            sql,
            parameters: parameters,
            types: types,
            describe: !trusted,
          ),
        ) ??
        ZoneTransaction.open(
          read.pool,
          () => execute(
            sql,
            parameters,
            scope: scope,
            types: types,
            trusted: trusted,
          ),
          settings: read.settings,
        );
  }

  /// Runs [sql] with [parameters] on a table that belongs to no one, from
  /// the replica when [fromReplica] and one is open outside a transaction.
  ///
  /// Outside a transaction it is one round trip. Behind a pooler in
  /// transaction mode, it runs in a transaction of its own that sets the
  /// settings of the connection first. Inside the transaction of the
  /// current zone it runs in the order of its statements, under the
  /// settings already in force, which it does not read. [types] gives the
  /// type of a parameter by its number, as [execute] says.
  static Future<PostgresAnswer> plain(
    String sql,
    List<Object?> parameters, {
    List<int> types = const [],
    bool fromReplica = false,
  }) {
    final transaction = ZoneTransaction.current;
    if (transaction != null) {
      return transaction.statement(
        null,
        (session) => session.execute(sql, parameters: parameters, types: types),
      );
    }
    final read = OpenPools.require().forRead(fromReplica: fromReplica);
    if (read.settings.isEmpty) {
      return read.pool.execute(sql, parameters: parameters, types: types);
    }
    return ZoneTransaction.once(
          read.pool,
          read.settings,
          (session) => session.execute(sql, parameters: parameters, types: types),
        ) ??
        ZoneTransaction.open(
          read.pool,
          () => plain(sql, parameters, types: types),
          settings: read.settings,
        );
  }

  /// The session a read runs on: the replica when [fromReplica] is true,
  /// one is open and no transaction runs, [session] otherwise.
  static DatabaseSession readSession({required bool fromReplica}) =>
      fromReplica && ZoneTransaction.current == null ? OpenPools.require().forRead(fromReplica: true).pool : session;

  /// The rows of [answer], keyed by column name.
  static List<Row> rowsOf(PostgresAnswer answer) => [
    for (final row in answer) Row(row.toColumnMap()),
  ];

  /// Runs [sql], with `$1`-style [parameters], on the tables of the server
  /// that have no row-level security, without journaling a bypass, and
  /// answers its rows.
  ///
  /// The engine runs its own statements on the tables of the server, such
  /// as the outbox of the reactions, every half second on every instance:
  /// journaling each as `Postgres.unscopedSql` does would bury the bypasses of the
  /// project, which are the lines the journal is there to show. Only a
  /// statement on a table of the server that serves no caller and has no
  /// row-level security goes here, since it runs through [plain], without
  /// a scope: outside a transaction in one round trip, inside one without
  /// sending settings. A statement on a table of the project goes through
  /// `Postgres.unscopedSql`, with the proof of who asked. Values always go in
  /// [parameters], never in [sql].
  ///
  /// ```dart
  /// await DatabaseStatements.internalSql(
  ///   r'DELETE FROM __trigger_outbox__ WHERE id = ANY($1::bigint[])',
  ///   [ids],
  /// );
  /// ```
  static Future<List<Row>> internalSql(
    String sql, [
    List<Object?> parameters = const [],
  ]) async {
    final result = await measured(
      null,
      sql,
      () => plain(sql, parameters),
    );
    return rowsOf(result);
  }
}
