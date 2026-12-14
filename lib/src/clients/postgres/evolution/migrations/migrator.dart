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

import 'package:engine/services.dart';
import 'package:scribe/src/clients/postgres/connection/database_session.dart';
import 'package:scribe/src/clients/postgres/errors/migration_error.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/migration.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the migrations, whose lines carry the scope
/// `database:migrations`.
const Logger _log = Logger('database:migrations');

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
/// The run itself, the lock, the statements and the checks, lives in
/// `scribe/core/services` (`PostgresPoolHandle.migrate`), so that every
/// runtime migrates alike; this class logs what it tells and throws the
/// errors of scribe.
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

  /// How long an instance waits for another to finish migrating.
  static const Duration lockWait = Duration(minutes: 30);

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
    try {
      await _pool.engine.migrate(
        own: own,
        migrations: {
          for (final MapEntry(key: owner, value: list) in migrations.entries)
            owner: [
              for (final migration in list)
                PostgresMigration(
                  name: migration.name,
                  sql: migration.sql,
                  isTransactional: migration.transactional,
                ),
            ],
        },
        onEvent: _logged,
      );
    } on PostgresMigrationChanged catch (change) {
      throw MigrationError.changed(
        change.owner,
        change.version,
        change.applied,
        change.current,
      );
    } on PostgresMigrationMissing catch (loss) {
      throw MigrationError.missing(loss.owner, loss.version, loss.name);
    }
  }

  /// Writes [event] to the log of the migrations.
  static void _logged(PostgresMigrationEvent event) => switch (event) {
    PostgresMigrationApplying(:final owner, :final version, :final name) =>
      _log.info(
        'applying migration',
        fields: {'owner': owner, 'version': version, 'name': name},
      ),
    PostgresIndexDropped(:final index) => _log.warning(
      'dropping an index a failed build left invalid',
      fields: {'index': index},
    ),
  };
}
