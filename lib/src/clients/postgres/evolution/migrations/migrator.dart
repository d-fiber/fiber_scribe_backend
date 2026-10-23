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

import 'package:engine/kit.dart' show ownTablesOf;
import 'package:engine/services.dart';
import 'package:scribe/src/clients/postgres/connection/database_session.dart';
import 'package:scribe/src/clients/postgres/errors/migration_error.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/migration.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the migrations, whose lines carry the scope
/// `database:migrations`.
const Logger _log = Logger('database:migrations');

/// The key of the Postgres advisory lock that serialises migrations across
/// instances, a number no other lock of the package uses.
const int _lock = 7234101001;

/// Creates the tables of scribe, then applies the migrations not yet
/// applied, once, whatever the number of instances starting together.
///
/// The tables of scribe are no migrations: under the same lock, before any
/// migration, the statements of each owner of [run]'s `own` run in a
/// transaction of their own (`ownTablesOf`), every one of them safe to run
/// again, and nothing is recorded. A database that lacks a table gets it,
/// and one that holds it is left as it is.
///
/// Every instance on Cloud Run or ECS may start at the same moment,
/// and an advisory lock lets one apply the migrations while the others wait,
/// then find nothing left to do. Each migration runs in its own transaction
/// with the row that records it, so a migration is either applied and
/// recorded, or neither. A migration already applied whose SQL changed stops
/// the start-up: a published migration is never edited. A migration runs
/// without the time limit of the queries, `statement_timeout` lifted for it,
/// but keeps their `lock_timeout`: one that waits for a lock fails the
/// start-up rather than hold every query queued behind it.
///
/// The SQL of a migration may change its session, as a script out of
/// `pg_dump` sets `search_path`, or as `SET ROLE` would. Handed back to the
/// pool, that connection would carry the change into the next request, so
/// a run that applied a migration closes its connection rather than return
/// it. The `search_path` a migration found is set back once it ran, so that
/// its record and the next migration land in the schema of the server;
/// another setting it changes holds for the migrations after it in the same
/// run, which run on that connection too: a connection per migration would
/// isolate them, at about 30 ms each to open.
///
/// [run] records each migration in `__migrations__`, keyed by owner and
/// version, with its name and checksum. It throws a [MigrationError] when a
/// recorded migration changed or went missing, and a [StateError] when
/// another instance holds the lock longer than [lockWait]. The pool must keep
/// its session, since the lock and `statement_timeout` live in it:
/// `Postgres.migrate` hands it the pool of `DATABASE_DIRECT_URL` behind a
/// pooler in transaction mode.
///
/// `Postgres.migrate` runs it, and a test can run one on its own:
///
/// ```dart
/// await Migrator(pool).run(
///   own: ['database'],
///   migrations: {
///     'app': [Migration('create_notes', 'CREATE TABLE notes (id uuid PRIMARY KEY)')],
///   },
/// );
/// ```
final class Migrator {
  /// A migrator working on `pool`.
  Migrator(this._pool);

  /// The pool the lock is held on and the migrations run on, one connection
  /// for the whole run, closed after it when a migration ran.
  final DatabasePool _pool;

  /// How long a statement of a migration may run: past any query, since a
  /// change of a large table takes its time, and stopping it halfway only
  /// leaves the start-up to try again.
  static const Duration _unbounded = Duration(days: 1);

  /// Creates the tables of each owner of [own], in order, then applies
  /// every migration of [migrations] not yet applied.
  ///
  /// [own] names owners of the tables of scribe, `database`, `trigger`,
  /// `mail`, `auth`, `storage`, `queue` or `cron`, an [ArgumentError] for
  /// another. [migrations] is read in its order, each list from version 1. The
  /// connection of the run goes back to the pool only when no migration
  /// ran on it, and is closed otherwise, whether the run ended or threw: a
  /// migration that fails after the one before lifted `statement_timeout`
  /// for the session would leave a connection without a time limit. Throws a
  /// [MigrationError] when a migration already applied has another checksum,
  /// or when the list of an owner is shorter than what was applied; the
  /// migrations applied before the error stay applied.
  Future<void> run({
    List<String> own = const [],
    Map<String, List<Migration>> migrations = const {},
  }) async {
    final connection = await _pool.lease();
    var ran = false;
    try {
      await _acquire(connection);
      try {
        for (final owner in own) {
          await _createOwn(connection, owner);
        }
        await connection.execute(_createTable);
        final applied = await _applied(connection);
        for (final MapEntry(key: owner, value: migrations)
            in migrations.entries) {
          _checkNoneMissing(applied, owner, migrations.length);
          for (final (index, migration) in migrations.indexed) {
            final version = index + 1;
            final recorded = applied['$owner/$version'];
            if (recorded == null) {
              ran = true;
              await _apply(connection, owner, version, migration);
            } else if (recorded.checksum != migration.checksum) {
              throw MigrationError.changed(
                owner,
                version,
                recorded.name,
                migration.name,
              );
            }
          }
        }
      } finally {
        await connection.execute('SELECT pg_advisory_unlock($_lock)');
      }
    } finally {
      await connection.release(discard: ran);
    }
  }

  /// Creates the tables of [owner] in one transaction, with the
  /// statements of the kit, the time limit of the queries lifted for them.
  static Future<void> _createOwn(PostgresLease connection, String owner) async {
    final sql = ownTablesOf(owner);
    await connection.execute('BEGIN', simple: true);
    try {
      final path = await _liftTimeout(connection.execute, local: true);
      await connection.execute(sql, simple: true, timeout: _unbounded);
      await _restorePath(connection.execute, path);
      await connection.execute('COMMIT', simple: true);
    } on Object {
      await connection.execute('ROLLBACK', simple: true);
      rethrow;
    }
  }

  /// The SQL that creates `__migrations__` when the database has none, one
  /// row per applied migration.
  static const String _createTable = '''
CREATE TABLE IF NOT EXISTS __migrations__ (
  owner text NOT NULL,
  version integer NOT NULL,
  name text NOT NULL,
  checksum text NOT NULL,
  applied_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (owner, version)
)''';

  /// The migrations already applied, by `owner/version`.
  static Future<Map<String, ({String name, String checksum})>> _applied(
    PostgresLease connection,
  ) async {
    final answer = await connection.execute(
      'SELECT owner, version, name, checksum FROM __migrations__',
    );
    return {
      for (final row in answer)
        '${row[0]}/${row[1]}': (
          name: row[2]! as String,
          checksum: row[3]! as String,
        ),
    };
  }

  /// Throws a [MigrationError] when a migration of [owner] past the [count]
  /// of its list was applied: one was removed from the end, and the next
  /// one added would take its number.
  static void _checkNoneMissing(
    Map<String, ({String name, String checksum})> applied,
    String owner,
    int count,
  ) {
    final missing = applied['$owner/${count + 1}'];
    if (missing != null) {
      throw MigrationError.missing(owner, count + 1, missing.name);
    }
  }

  /// Runs [migration] outside a transaction, after dropping the indexes a
  /// failed concurrent build left invalid, then records it.
  ///
  /// `statement_timeout` is lifted for the session, which the run closes
  /// once its migrations are applied.
  static Future<void> _applyOutside(
    PostgresLease connection,
    String owner,
    int version,
    Migration migration,
  ) async {
    final path = await _liftTimeout(connection.execute, local: false);
    final invalid = await connection.execute(
      "SELECT quote_ident(n.nspname) || '.' || quote_ident(c.relname) "
      'FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid '
      'JOIN pg_namespace n ON n.oid = c.relnamespace '
      'WHERE NOT i.indisvalid AND n.nspname = current_schema()',
    );
    for (final row in invalid) {
      _log.warning(
        'dropping an index a failed build left invalid',
        fields: {'index': row[0]},
      );
      await connection.execute(
        'DROP INDEX CONCURRENTLY IF EXISTS ${row[0]}',
        timeout: _unbounded,
      );
    }
    await connection.execute(migration.sql, simple: true, timeout: _unbounded);
    await _restorePath(connection.execute, path);
    await _record(connection.execute, owner, version, migration);
  }

  /// Lifts `statement_timeout` through [execute], for its transaction when
  /// [local] and for its session otherwise, and answers the `search_path`
  /// it had, which [_restorePath] sets back; one statement for both.
  static Future<String> _liftTimeout(
    _Execute execute, {
    required bool local,
  }) async {
    final answer = await execute(
      r"SELECT set_config('statement_timeout', '0', $1), "
      "current_setting('search_path')",
      parameters: [local],
      types: const [PostgresTypes.boolean],
    );
    return answer.single[1]! as String;
  }

  /// Sets `search_path` back to [path] for the session [execute] runs on,
  /// whatever the migration that just ran set it to.
  ///
  /// It is set for the session even inside the transaction of a migration:
  /// a `SET` there outlives the commit, and a value set for the transaction
  /// only would leave it to the next migration.
  static Future<void> _restorePath(_Execute execute, String path) => execute(
    r"SELECT set_config('search_path', $1, false)",
    parameters: [path],
    types: const [PostgresTypes.text],
  );

  /// Takes the lock of the migrations, asking again every quarter of a
  /// second rather than waiting inside one statement.
  ///
  /// A statement that waits for a lock is a transaction left open, and a
  /// concurrent index build waits for every open transaction to end: an
  /// instance waiting with `pg_advisory_lock` while another builds an index
  /// would deadlock with it. Between two tries, this one holds nothing.
  ///
  /// Throws a [StateError] after [lockWait] without the lock.
  static Future<void> _acquire(PostgresLease connection) async {
    final watch = Stopwatch()..start();
    while (true) {
      final taken = await connection.execute(
        'SELECT pg_try_advisory_lock($_lock)',
      );
      if (taken.single[0] == true) return;
      if (watch.elapsed > lockWait) {
        throw StateError(
          'Another instance held the lock of the migrations for more than '
          '${lockWait.inMinutes} minutes.',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  /// How long an instance waits for another to finish the migrations.
  static const Duration lockWait = Duration(minutes: 30);

  /// Records in `__migrations__` that [migration], version [version] of
  /// [owner], is applied, through [execute].
  static Future<void> _record(
    _Execute execute,
    String owner,
    int version,
    Migration migration,
  ) => execute(
    'INSERT INTO __migrations__ (owner, version, name, checksum) '
    r'VALUES ($1, $2, $3, $4)',
    parameters: [owner, version, migration.name, migration.checksum],
  );

  /// Runs [migration], version [version] of [owner], and records it.
  ///
  /// A transactional one runs with its record in one transaction, with
  /// `statement_timeout` lifted for it and `search_path` set back before
  /// the record; another goes through [_applyOutside].
  static Future<void> _apply(
    PostgresLease connection,
    String owner,
    int version,
    Migration migration,
  ) async {
    _log.info(
      'applying migration',
      fields: {
        'owner': owner,
        'version': version,
        'name': migration.name,
      },
    );
    if (!migration.transactional) {
      await _applyOutside(connection, owner, version, migration);
      return;
    }
    await connection.execute('BEGIN', simple: true);
    try {
      final path = await _liftTimeout(connection.execute, local: true);
      await connection.execute(
        migration.sql,
        simple: true,
        timeout: _unbounded,
      );
      await _restorePath(connection.execute, path);
      await _record(connection.execute, owner, version, migration);
      await connection.execute('COMMIT', simple: true);
    } on Object {
      await connection.execute('ROLLBACK', simple: true);
      rethrow;
    }
  }
}

/// A statement sent on the connection of the run, as
/// [PostgresLease.execute] sends it.
typedef _Execute =
    Future<PostgresAnswer> Function(
      String sql, {
      List<Object?> parameters,
      List<int> types,
      bool simple,
      Duration? timeout,
    });
