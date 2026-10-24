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

import 'dart:async';
import 'dart:math';

import 'package:engine/kit.dart' show TableSchema;
import 'package:engine/services.dart';
import 'package:meta/meta.dart';
import 'package:scribe/src/clients/postgres/connection/database_pools.dart';
import 'package:scribe/src/clients/postgres/connection/database_session.dart';
import 'package:scribe/src/clients/postgres/connection/database_url.dart';
import 'package:scribe/src/clients/postgres/connection/transaction.dart';
import 'package:scribe/src/clients/postgres/errors/schema_mismatch_error.dart';
import 'package:scribe/src/clients/postgres/errors/sql_state.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/migrations.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/migrator.dart';
import 'package:scribe/src/clients/postgres/evolution/verification/verification.dart';
import 'package:scribe/src/clients/postgres/protection/audit/audit_entry.dart';
import 'package:scribe/src/clients/postgres/protection/audit/audit_history.dart';
import 'package:scribe/src/clients/postgres/protection/encryption/column_keys.dart';
import 'package:scribe/src/clients/postgres/protection/encryption/search_key.dart';
import 'package:scribe/src/clients/postgres/protection/owner/owner_export.dart';
import 'package:scribe/src/clients/postgres/protection/owner/row_scope.dart';
import 'package:scribe/src/clients/postgres/reaction/change_backlog.dart';
import 'package:scribe/src/clients/postgres/reaction/reactions.dart';
import 'package:scribe/src/clients/postgres/retention/expiry_purge.dart';
import 'package:scribe/src/clients/postgres/sql/raw/row.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/scope/caller.dart';
import 'package:scribe/src/types/scope/request_scope.dart';
import 'package:scribe/src/types/scope/system.dart';

/// The logger of the package, whose lines carry the scope `database`.
const Logger _log = Logger('database');

/// The connection to Postgres, opened once per isolate of the server.
///
/// Every table, migration, transaction and job of the server goes through
/// one pool, configured once from `DATABASE_URL`. Kept static, it is
/// reached from any function without being handed down, and a transaction
/// follows the zone instead of a session passed by hand, so no query can be
/// left out of it. Postgres is Postgres on every target, a container on a
/// VPS, Cloud SQL or RDS: only the address changes.
///
/// [open] connects and checks that Postgres answers. The static [migrate]
/// applies the migrations and refuses to start on a schema the models cannot
/// use. [transaction] and [serializable] run a body in a transaction. The
/// members that take a [System] step past the owner filter and write a line
/// to the journal. A member that reaches Postgres throws a [BindingError]
/// before [open].
///
/// It is internal to scribe: a project reaches the same members through
/// `DatabaseCapability`, and its tables through the `Database` class that
/// the generator of `scribe_cli` writes in its `lib/gen/capabilities/database.dart`.
///
/// The generated server opens it before the `init` of the project,
/// migrates once `init` has registered the migrations, then starts the
/// delivery of the reactions:
///
/// ```dart
/// await Postgres.open(environment.get<String>('DATABASE_URL'));
/// await init();
/// await Postgres.migrate();
/// Postgres.start();
/// ```
abstract final class Postgres {
  /// The pools of the open database, null before [open] and after [close].
  static DatabasePools? _pools;

  /// The time from which a statement writes a `slow query` warning when no
  /// database is open to say otherwise.
  static const Duration _defaultSlowQuery = Duration(milliseconds: 500);

  /// The session queries run on: the transaction of the current zone,
  /// whose statements run in its order and without settings, or the pool
  /// outside any.
  ///
  /// Throws a [BindingError] before [open].
  @internal
  static DatabaseSession get session =>
      ZoneTransaction.current?.session ?? _requirePools().main;

  /// Runs [statement], the SQL [sql] on [table] or raw when null, and
  /// accounts for its time.
  ///
  /// The request it serves counts it in its tallies, `db_queries` and
  /// `db_ms`, which its access line carries; a statement slower than
  /// `slow_query_ms` writes a `slow query` warning, with the SQL, whose
  /// values are parameters and never in the text.
  @internal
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
      if (elapsed >= (_pools?.slowQuery ?? _defaultSlowQuery)) {
        _log.warning(
          'slow query',
          fields: {
            'table': ?table,
            'verb': _verb(sql),
            'duration_ms': elapsed.inMicroseconds / 1000,
            'sql': sql.length <= 512 ? sql : '${sql.substring(0, 512)}...',
          },
        );
      }
    }
  }

  /// The first word of [sql] in capitals, such as `SELECT`, or null when
  /// [sql] holds no word; it names a statement in the journal without its
  /// text.
  static String? _verb(String sql) =>
      RegExp(r'^\s*(\w+)').firstMatch(sql)?.group(1)?.toUpperCase();

  /// Removes the rows past their `expires`, and the changes of the history
  /// past the `keep` of their `audited`, of every table registered with the
  /// migrations, and answers how many of each it removed.
  ///
  /// A row kept past its use is a cost and, when it names a person, a breach
  /// of the GDPR, and nothing removes it unless something runs.
  ///
  /// Each table is removed [batchSize] rows at a time, each batch in a
  /// transaction of its own, so that a large backlog never holds a lock for
  /// long. The removal runs past the owner filter, proved by [system] and
  /// journaled. The answer is keyed by table, and by `__audit__:<table>` for
  /// a history.
  ///
  /// A cron of the project runs it every hour:
  ///
  /// ```dart
  /// @cron
  /// CronClient databaseRetention(CronClientBuilder c) => c
  ///   ..schedule(Schedule.every(const Duration(hours: 1)))
  ///   ..run((run) => DatabaseCapability.purgeExpired(run.system));
  /// ```
  static Future<Map<String, int>> purgeExpired(
    System system, {
    int batchSize = 1000,
  }) async {
    recordBypass(system, null, 'DELETE purgeExpired');
    return purgeExpiredRows(batchSize);
  }

  /// The number of rows of the table of [schema] as Postgres last counted
  /// them, read from its statistics and not from the rows.
  ///
  /// A count of a large table reads every row; this one costs nothing and
  /// is close after the last `ANALYZE`, which autovacuum runs on its own.
  /// It counts the rows of every owner, so it is read past the owner
  /// filter, proved by [system]; -1 before the table was ever analyzed.
  static Future<int> estimatedRows(System system, TableSchema schema) async {
    recordBypass(system, schema.name, 'SELECT reltuples');
    final answer = await plain(
      'SELECT reltuples::bigint FROM pg_class '
      r'WHERE oid = $1::regclass',
      [SqlIdentifier.quote(schema.name)],
      types: const [PostgresTypes.text],
    );
    return answer.single[0]! as int;
  }

  /// Computes the materialized view [view] again from its query, and
  /// answers when its new rows are in.
  ///
  /// A view with a key refreshes `CONCURRENTLY`, through the unique index
  /// of its key, so that reads go on meanwhile; one without locks its reads
  /// until it is done. It runs past the owner filter, proved by [system],
  /// since the view holds the rows of every owner.
  ///
  /// Throws a [StateError] when [view] is not a materialized view.
  static Future<void> refresh(System system, TableSchema view) async {
    if (!(view.view?.materialized ?? false)) {
      throw StateError('${view.name} is not a materialized view.');
    }
    final concurrently = view.primaryKey.isNotEmpty;
    final sql =
        'REFRESH MATERIALIZED VIEW ${concurrently ? 'CONCURRENTLY ' : ''}'
        '${SqlIdentifier.quote(view.name)}';
    recordBypass(system, view.name, sql);
    await execute(sql, const [], scope: const RowScope.system());
  }

  /// The last [limit] changes of the row of [table] whose key is [key],
  /// newest first; empty for a table that is not audited.
  ///
  /// The history holds the changes of every owner, so it is read past the
  /// owner filter, proved by [system], and journaled as a bypass.
  static Future<List<AuditEntry>> history(
    System system,
    String table,
    Object key, {
    int limit = 1000,
  }) async {
    recordBypass(system, table, 'SELECT history');
    return readHistory(table, key, limit);
  }

  /// Writes to the journal that [system] stepped past the owner filter, on
  /// [table] or through raw SQL when null, with the verb of [sql].
  ///
  /// The line names the origin of the proof, the request it served and the
  /// account behind it when there is one, so that what read or wrote past
  /// the filter can be told afterwards.
  @internal
  static void recordBypass(System system, String? table, String sql) {
    final scope = RequestScope.current;
    _log.info(
      'owner filter bypassed',
      fields: {
        'origin': system.origin,
        'table': ?table,
        'verb': _verb(sql),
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
  @internal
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
    final read = _requirePools().forRead(fromReplica: fromReplica);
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
  @internal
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
    final read = _requirePools().forRead(fromReplica: fromReplica);
    if (read.settings.isEmpty) {
      return read.pool.execute(sql, parameters: parameters, types: types);
    }
    return ZoneTransaction.once(
          read.pool,
          read.settings,
          (session) =>
              session.execute(sql, parameters: parameters, types: types),
        ) ??
        ZoneTransaction.open(
          read.pool,
          () => plain(sql, parameters, types: types),
          settings: read.settings,
        );
  }

  /// Starts delivering the reactions to the changes of the tables, which
  /// [migrate] has installed by then.
  ///
  /// The generated server calls it once the database is migrated, before
  /// it listens.
  static void start() => Reactions.start();

  /// Opens the pool to the database at [url], and checks that it answers.
  ///
  /// Every pool is opened and checked before any is used: when one does not
  /// answer, those already opened are closed and the database stays as it
  /// was. Once all answer, the pools of a previous [open] are closed, as
  /// [close] does, and the probes and the closing registered then are
  /// replaced, so that opening again never leaves a probe asking a closed
  /// pool.
  ///
  /// [certificateAuthority], the PEM of `DATABASE_CA_CERT`, is the only
  /// authority trusted for the certificate of the database, as Cloud SQL and
  /// RDS need.
  ///
  /// [encryptionKeys], `DATABASE_ENCRYPTION_KEYS`, are the keys of the
  /// columns declared `encrypted`, read by [ColumnKeys.use].
  ///
  /// [searchKey], `DATABASE_SEARCH_KEY`, is the key of the blind indexes
  /// of the columns declared `searchable`, read by [SearchKey.use].
  ///
  /// [readUrl], `DATABASE_READ_URL`, is a read replica, which a query reads
  /// from only when it says `fromReplica()`.
  ///
  /// [sharedBy] is the number of isolates of this process that each open
  /// the database, among which the `pool` of each address is divided
  /// (`DatabaseUrl.parse`); a production server of several isolates passes
  /// its number of isolates.
  ///
  /// [directUrl], `DATABASE_DIRECT_URL`, reaches Postgres without the pooler
  /// that [url] names with `pooler=transaction`: the migrations, the jobs
  /// that run once and the check of the schema hold a session, which a
  /// pooler in transaction mode does not keep.
  ///
  /// Throws a [ConfigurationError] when [url] is not usable, or says
  /// `pooler=transaction` while [directUrl] is not given or names a pooler
  /// too. Throws a [StateError] when Postgres does not answer: the server
  /// does not start without its database.
  static Future<void> open(
    String url, {
    String? certificateAuthority,
    String? encryptionKeys,
    String? searchKey,
    String? readUrl,
    String? directUrl,
    int sharedBy = 1,
  }) async {
    ColumnKeys.use(encryptionKeys);
    SearchKey.use(searchKey);
    final address = DatabaseUrl.parse(
      url,
      certificateAuthority: certificateAuthority,
      sharedBy: sharedBy,
    );
    DatabaseUrl? direct;
    if (address.transactionPooler) {
      if (directUrl == null || directUrl.isEmpty) {
        throw ConfigurationError.missing('DATABASE_DIRECT_URL');
      }
      direct = DatabaseUrl.parse(
        directUrl,
        certificateAuthority: certificateAuthority,
        variable: 'DATABASE_DIRECT_URL',
        application: 'backend-direct',
        sharedBy: sharedBy,
      );
      if (direct.transactionPooler) {
        throw ConfigurationError.invalid(
          'DATABASE_DIRECT_URL',
          'an address of Postgres itself, not of a pooler',
        );
      }
    }
    final replicaAddress = readUrl == null || readUrl.isEmpty
        ? null
        : DatabaseUrl.parse(
            readUrl,
            certificateAuthority: certificateAuthority,
            variable: 'DATABASE_READ_URL',
            application: 'backend-replica',
            sharedBy: sharedBy,
          );
    final pools = await DatabasePools.open(
      address,
      direct: direct,
      replica: replicaAddress,
    );
    await close();
    _pools = pools;
    _log.info(
      'opened',
      fields: {
        'host': address.hosts,
        'database': address.database,
        'pool': address.maxConnections,
      },
    );
  }

  /// The session a read runs on: the replica when [fromReplica] is true,
  /// one is open and no transaction runs, [session] otherwise.
  @internal
  static DatabaseSession readSession({required bool fromReplica}) =>
      fromReplica && ZoneTransaction.current == null
      ? _requirePools().forRead(fromReplica: true).pool
      : session;

  /// Creates the tables of scribe, those of the driver itself, `database`
  /// and `trigger`, then those of each capability that registered its own,
  /// applies every registered migration not yet applied, compares the
  /// registered tables to the database, and installs the capture of each
  /// table that has reactions.
  ///
  /// Throws a [SchemaMismatchError] when a table differs from its model, so
  /// that the server does not start on a database its models cannot use.
  static Future<void> migrate() async {
    await Migrator(_requirePools().sessionPool).run(
      own: ['database', 'trigger', ...Migrations.own],
      migrations: Migrations.registered,
    );
    await verify(Migrations.tables);
    await Reactions.install();
  }

  /// The changes waiting for their reaction: how many, since when, and how
  /// many failed every attempt.
  ///
  /// A backlog that grows says the reactions are slower than the writes or
  /// keep failing; a health check or a dashboard reads it:
  ///
  /// ```dart
  /// final backlog = await Postgres.changeBacklog();
  /// ```
  static Future<ChangeBacklog> changeBacklog() => Reactions.backlog();

  /// Gives every change whose reaction failed every attempt its attempts
  /// again, once the reaction is fixed, and answers how many.
  ///
  /// The outbox holds the changes of every owner, so it runs past the owner
  /// filter, proved by [system], and journaled as a bypass:
  ///
  /// ```dart
  /// await Postgres.retryFailedChanges(run.system);
  /// ```
  static Future<int> retryFailedChanges(System system) {
    recordBypass(system, '__trigger_outbox__', 'UPDATE retryFailedChanges');
    return Reactions.retryFailed();
  }

  /// Compares each of [schemas] with the database, after the migrations.
  ///
  /// Throws a [SchemaMismatchError] listing every difference with the SQL
  /// that would close it: a missing table or column, another type, `NOT
  /// NULL` on one side only, another primary key, a missing foreign key, a
  /// missing enum value, a row-level security that is not the model's, and
  /// for an owned table a role that bypasses it. The server then does not
  /// start, rather than fail at the first query of a model the database
  /// cannot hold, or serve an owned table with one barrier instead of two.
  static Future<void> verify(List<TableSchema> schemas) async {
    final found = await differences(schemas);
    if (found.isNotEmpty) throw SchemaMismatchError(found);
  }

  /// Each difference [verify] would name between [schemas] and the
  /// database, `- what:` then the SQL that closes it when there is one;
  /// empty when they match.
  ///
  /// It reads, and changes nothing; `MigrationDraft` turns its answer into
  /// the text of the next migration.
  static Future<List<String>> differences(List<TableSchema> schemas) async => [
    for (final difference in await differencesOf(
      _requirePools().sessionPool,
      schemas,
    ))
      '$difference',
  ];

  /// Whether the current zone runs inside [transaction].
  ///
  /// A package that must act only once the transaction commits, like a
  /// queue that holds its jobs until then, reads it to choose its way.
  static bool get inTransaction => ZoneTransaction.current != null;

  /// Runs [body] in a transaction, committed when it returns and rolled back
  /// when it throws.
  ///
  /// ```dart
  /// await Postgres.transaction(() async {
  ///   await orderTable.insert(draft);
  ///   await stockTable.where((o) => o.id.eq(item)).update((o) => o.reserved(true));
  /// });
  /// ```
  ///
  /// Every query [body] runs, on a table or through [unscopedSql], and in
  /// every function it calls, takes part: none has to be handed the
  /// transaction, so none can be left out of it. A query started inside and
  /// left running after [body] completes throws a [StateError] instead of
  /// running outside.
  ///
  /// A transaction opened inside another runs under a savepoint: when its
  /// body throws, what it wrote is undone and the outer one goes on;
  /// otherwise it commits or rolls back with the outer one. Its body runs
  /// alone: a statement of the outer one run beside it throws a
  /// [StateError], since the savepoint would take it along.
  ///
  /// A write a table answers as refused, a duplicate or a missing parent,
  /// undoes itself alone and leaves the transaction usable (`WriteFailure`).
  /// When [body] throws, the transaction rolls back and the connection goes
  /// back to the pool, whatever the error. A body that sends nothing sends
  /// no `BEGIN`.
  static Future<T> transaction<T>(Future<T> Function() body) {
    final current = ZoneTransaction.current;
    if (current != null) return current.nested(body);
    return ZoneTransaction.open(
      _requirePools().main,
      body,
      settings: _requirePools().mainSettings,
    );
  }

  /// Runs [body] in a `SERIALIZABLE` transaction, run again when Postgres
  /// refuses it for a conflict with another transaction.
  ///
  /// ```dart
  /// await Postgres.serializable(() async {
  ///   final booked = await seatTable.where((o) => o.show.eq(show)).count();
  ///   if (booked >= capacity) throw const Refusal.conflict('sold out');
  ///   await seatTable.insert(draft);
  /// });
  /// ```
  ///
  /// Postgres then guarantees the outcome of running the transactions one
  /// after the other: two that each count the seats and each book the last
  /// one cannot both commit. The one it refuses, a serialization failure
  /// (`40001`) or a deadlock (`40P01`), runs again from the start, up to
  /// [serializableAttempts] times with a short random wait. [body] may thus
  /// run more than once, and does nothing outside the database: a message
  /// to send goes in a queue job pushed after the transaction.
  ///
  /// Inside a serializable transaction it runs under a savepoint, as a
  /// [transaction] inside another does. Inside a transaction of another
  /// isolation it throws a [StateError], since the isolation of a
  /// transaction cannot change once it started.
  static Future<T> serializable<T>(Future<T> Function() body) async {
    final current = ZoneTransaction.current;
    if (current != null) {
      if (current.serializable) return current.nested(body);
      throw StateError(
        'Postgres.serializable runs inside Postgres.transaction, whose '
        'isolation cannot change: open the serializable one outside.',
      );
    }
    for (var attempt = 1; ; attempt++) {
      try {
        return await ZoneTransaction.open(
          _requirePools().main,
          body,
          settings: _requirePools().mainSettings,
          serializable: true,
        );
      } on PostgresServerError catch (error) {
        if (!_retried.contains(SqlState.of(error)) ||
            attempt >= serializableAttempts) {
          rethrow;
        }
        _log.info(
          'serializable transaction run again',
          fields: {'attempt': attempt, 'code': error.code},
        );
        await Future<void>.delayed(
          Duration(milliseconds: 5 + _jitter.nextInt(20 * attempt)),
        );
      }
    }
  }

  /// How many times [serializable] runs a transaction that Postgres keeps
  /// refusing, before it lets the failure through.
  static const int serializableAttempts = 5;

  /// The errors [serializable] runs a transaction again for: a
  /// serialization failure and a deadlock.
  static const Set<SqlState> _retried = {
    SqlState.serializationFailure,
    SqlState.deadlockDetected,
  };

  /// The source of the random wait before [serializable] runs a transaction
  /// again, so that two refused transactions do not collide a second time.
  static final Random _jitter = Random();

  /// Every row that the account [ownerId] owns, table by table, for the
  /// right of a person to the data held about them.
  ///
  /// ```dart
  /// await for (final (table, row) in Postgres.exportOwner(system, accountId)) {
  ///   archive.add(table, row);
  /// }
  /// ```
  ///
  /// It reads each table registered with its migrations whose rows have an
  /// owner, a thousand rows at a time in the order of the key. A secret
  /// column stays out, and an encrypted one comes out decrypted, since the
  /// person it is about receives it. The tables of a package that hold an
  /// account without an owner column, the credentials of `auth`, are the
  /// package's to export.
  static Stream<(String, Map<String, Object?>)> exportOwner(
    System system,
    String ownerId,
  ) async* {
    recordBypass(system, null, 'SELECT exportOwner');
    yield* exportOwnerRows(ownerId);
  }

  /// Runs [sql], with `$1`-style [parameters], and answers its rows.
  ///
  /// It is the way out for what tables cannot say, a CTE or a window
  /// function, and runs inside the transaction of the current zone when
  /// there is one. Its name says what it costs: no owner filter is
  /// applied, neither the one of the tables nor the row-level security of
  /// Postgres, so it takes the [system] proof that the code serves no
  /// account, and the query must restrict the rows itself. Values always go
  /// in [parameters], never in [sql]. A statement that is not a `SELECT`
  /// wakes the delivery of the reactions once it commits, since it may
  /// have changed a table they watch.
  ///
  /// Its columns may be of any type, an enum or a composite a migration
  /// created, so the statement is described before it runs, one round trip
  /// more: the driver then learns each type before the rows arrive, where
  /// a type it does not know would otherwise hang the connection. The label
  /// of an enum reads as a [String]; a type the binding does not read comes
  /// back as a `PostgresUndecoded`.
  static Future<List<Row>> unscopedSql(
    System system,
    String sql, [
    List<Object?> parameters = const [],
  ]) async {
    recordBypass(system, null, sql);
    final result = await measured(
      null,
      sql,
      () => execute(
        sql,
        parameters,
        scope: const RowScope.system(),
        trusted: false,
      ),
    );
    if (_verb(sql) != 'SELECT') Reactions.written(null);
    return _rows(result);
  }

  /// Runs [sql], with `$1`-style [parameters], on the tables of the server
  /// that have no row-level security, without journaling a bypass, and
  /// answers its rows.
  ///
  /// The engine runs its own statements on the tables of the server, such
  /// as the outbox of the reactions, every half second on every instance:
  /// journaling each as [unscopedSql] does would bury the bypasses of the
  /// project, which are the lines the journal is there to show. Only a
  /// statement on a table of the server that serves no caller and has no
  /// row-level security goes here, since it runs through [plain], without
  /// a scope: outside a transaction in one round trip, inside one without
  /// sending settings. A statement on a table of the project goes through
  /// [unscopedSql], with the proof of who asked. Values always go in
  /// [parameters], never in [sql].
  ///
  /// ```dart
  /// await Postgres.internalSql(
  ///   r'DELETE FROM __trigger_outbox__ WHERE id = ANY($1::bigint[])',
  ///   [ids],
  /// );
  /// ```
  @internal
  static Future<List<Row>> internalSql(
    String sql, [
    List<Object?> parameters = const [],
  ]) async {
    final result = await measured(
      null,
      sql,
      () => plain(sql, parameters),
    );
    return _rows(result);
  }

  /// The rows of [answer], keyed by column name.
  static List<Row> _rows(PostgresAnswer answer) => [
    for (final row in answer) Row(row.toColumnMap()),
  ];

  /// Closes the pool, the replica and the direct pool, letting queries in
  /// flight finish.
  ///
  /// `closeOnSignal` calls it at shutdown. Once it returns, every member throws
  /// a [BindingError] until [open] runs again; it does nothing when nothing
  /// is open.
  static Future<void> close() async {
    await Reactions.stop();
    final pools = _pools;
    _pools = null;
    await pools?.close();
  }

  /// The pools of the open database.
  ///
  /// Throws a [BindingError] before [open], naming `Postgres.open`.
  static DatabasePools _requirePools() =>
      _pools ??
      (throw BindingError.byServer(
        'the database',
        testing: 'call DatabaseCapability.open',
      ));
}
