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

import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/protection/audit/audit_entry.dart';
import 'package:scribe/src/clients/postgres/reaction/change_backlog.dart';
import 'package:scribe/src/clients/postgres/schema/table_schema.dart';
import 'package:scribe/src/clients/postgres/sql/raw/row.dart';
import 'package:scribe/src/types/scope/system.dart';

/// The database of a project: its connection, its transactions, and what
/// steps past the owner filter of its tables.
///
/// The connection to Postgres lives in the client of scribe, which the rest
/// of scribe shares and which no project reaches. This class is the part of
/// it a project calls, so that the client can change without breaking a
/// project, and so that a project reaches the database the way it reaches
/// every other capability, by its class: the mail by `SmtpCapability`, the
/// queues by `QueueCapability`.
///
/// A project rarely names it. The generator of `scribe_cli` writes, in its
/// `lib/gen/capabilities/database.dart`, a class `Database` that holds one static member
/// per table the project declares with `@database`, and forwards here the
/// members a route or a job calls, [transaction] first. The members that
/// open, migrate and close the connection are called by the generated
/// server, in `.scribe/`, and by the setup of a test. A member that reaches
/// Postgres throws a `BindingError` before [open].
///
/// ```dart
/// await Database.transaction(() async {
///   await Database.todos.insert(TodoDraft(title: 'Buy milk'));
///   await Queue.emails.push(email);
/// });
/// ```
abstract final class DatabaseCapability {
  /// Opens the pool to the database at [url], and checks that it answers.
  ///
  /// The generated server calls it with `DATABASE_URL` and the variables
  /// that go with it, [certificateAuthority] from `DATABASE_CA_CERT`,
  /// [encryptionKeys] from `DATABASE_ENCRYPTION_KEYS`, [searchKey] from
  /// `DATABASE_SEARCH_KEY`, [readUrl] from `DATABASE_READ_URL` and
  /// [directUrl] from `DATABASE_DIRECT_URL`; [sharedBy] is the number of
  /// isolates that divide the pool among them. A test calls it with the
  /// address of its database.
  ///
  /// Throws a `ConfigurationError` when an address is not usable, and a
  /// [StateError] when Postgres does not answer.
  ///
  /// ```dart
  /// await DatabaseCapability.open(Platform.environment['DATABASE_TEST_URL']!);
  /// ```
  static Future<void> open(
    String url, {
    String? certificateAuthority,
    String? encryptionKeys,
    String? searchKey,
    String? readUrl,
    String? directUrl,
    int sharedBy = 1,
  }) => Postgres.open(
    url,
    certificateAuthority: certificateAuthority,
    encryptionKeys: encryptionKeys,
    searchKey: searchKey,
    readUrl: readUrl,
    directUrl: directUrl,
    sharedBy: sharedBy,
  );

  /// Applies the migrations of scribe, then every registered one not yet
  /// applied, and compares the registered tables with the database.
  ///
  /// Throws a `SchemaMismatchError` when a table differs from its model,
  /// so that the server does not start on a database its models cannot
  /// use.
  static Future<void> migrate() => Postgres.migrate();

  /// Starts the delivery of the reactions to the changes of the tables,
  /// once the migrations ran; the generated server calls it.
  static void start() => Postgres.start();

  /// Stops the reactions and closes the pools; nothing before [open].
  static Future<void> close() => Postgres.close();

  /// Whether the current zone runs inside [transaction] or [serializable].
  static bool get inTransaction => Postgres.inTransaction;

  /// Runs [body] in a transaction, committed when it completes and rolled
  /// back when it throws, and answers what it answers.
  ///
  /// Every statement of [body], on any table, joins it, and so does a job
  /// pushed to a queue, which leaves only once the transaction commits.
  /// Inside another transaction, [body] runs under a savepoint: when it
  /// throws, what it wrote is undone and the outer transaction goes on. A
  /// write a table answers as refused leaves the transaction usable.
  ///
  /// ```dart
  /// final order = await DatabaseCapability.transaction(() async {
  ///   final written = await Database.orders.insert(draft);
  ///   await Queue.receipts.push(Receipt(written.id));
  ///   return written;
  /// });
  /// ```
  static Future<T> transaction<T>(Future<T> Function() body) =>
      Postgres.transaction(body);

  /// Runs [body] in a `SERIALIZABLE` transaction, run again when Postgres
  /// refuses it for a conflict with another, up to
  /// `serializableAttempts` times.
  ///
  /// [body] may run several times, so it must not act outside the
  /// database. Throws a [StateError] inside a transaction of another
  /// isolation.
  static Future<T> serializable<T>(Future<T> Function() body) =>
      Postgres.serializable(body);

  /// Removes the rows past their `expires`, and the changes of the history
  /// past the `keep` of their `audited`, of every registered table, and
  /// answers how many of each it removed, past the owner filter that
  /// [system] proves; [batchSize] rows go at a time.
  ///
  /// ```dart
  /// final removed = await DatabaseCapability.purgeExpired(run.system);
  /// ```
  static Future<Map<String, int>> purgeExpired(
    System system, {
    int batchSize = 1000,
  }) => Postgres.purgeExpired(system, batchSize: batchSize);

  /// The number of rows of the table of [schema] as Postgres last counted
  /// them, past the owner filter that [system] proves; -1 before the table
  /// was ever analyzed.
  static Future<int> estimatedRows(System system, TableSchema schema) =>
      Postgres.estimatedRows(system, schema);

  /// Refreshes the materialized [view], past the owner filter that
  /// [system] proves.
  ///
  /// Throws a [StateError] when [view] is not a materialized view.
  static Future<void> refresh(System system, TableSchema view) =>
      Postgres.refresh(system, view);

  /// The last [limit] changes of the row [key] of the audited [table],
  /// newest first, past the owner filter that [system] proves.
  ///
  /// A row changed more than [limit] times answers its latest changes.
  ///
  /// ```dart
  /// final changes = await DatabaseCapability.history(system, 'orders', id);
  /// changes.first.operation; // the latest change, AuditOperation.delete
  /// ```
  static Future<List<AuditEntry>> history(
    System system,
    String table,
    Object key, {
    int limit = 1000,
  }) => Postgres.history(system, table, key, limit: limit);

  /// How many changes of the tables wait for their reactions, and how many
  /// failed every attempt, for a route that watches them.
  static Future<ChangeBacklog> changeBacklog() => Postgres.changeBacklog();

  /// Gives every change whose reaction failed every attempt its attempts
  /// again, once the reaction is fixed, and answers how many, past the
  /// owner filter that [system] proves.
  static Future<int> retryFailedChanges(System system) =>
      Postgres.retryFailedChanges(system);

  /// Every row the account [ownerId] owns, table by table, for the export
  /// the GDPR gives a person, past the owner filter that [system] proves.
  static Stream<(String, Map<String, Object?>)> exportOwner(
    System system,
    String ownerId,
  ) => Postgres.exportOwner(system, ownerId);

  /// Runs [sql], with `$1`-style [parameters], past the owner filter that
  /// [system] proves, and answers its rows.
  ///
  /// The values go in [parameters], never in [sql].
  ///
  /// ```dart
  /// final rows = await Database.unscopedSql(system, sql, parameters);
  /// ```
  static Future<List<Row>> unscopedSql(
    System system,
    String sql, [
    List<Object?> parameters = const [],
  ]) => Postgres.unscopedSql(system, sql, parameters);

  /// Compares each of [schemas] with the database, after the migrations.
  ///
  /// Throws a `SchemaMismatchError` listing every difference with the SQL
  /// that would close it.
  static Future<void> verify(List<TableSchema> schemas) =>
      Postgres.verify(schemas);

  /// Each difference [verify] would name between [schemas] and the
  /// database, empty when they match, from which `MigrationDraft` writes
  /// the next migration.
  static Future<List<String>> differences(List<TableSchema> schemas) =>
      Postgres.differences(schemas);
}
