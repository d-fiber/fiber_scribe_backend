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

import 'package:meta/meta.dart';
import 'package:scribe/src/clients/postgres/reaction/reactions.dart';
import 'package:scribe/src/clients/postgres/reaction/row_change.dart';
import 'package:scribe/src/clients/postgres/reaction/table_reactions.dart';
import 'package:scribe/src/clients/postgres/schema/table_schema.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/clients/postgres/table/condition/condition.dart';
import 'package:scribe/src/clients/postgres/table/field/field.dart';
import 'package:scribe/src/clients/postgres/table/query/query.dart';
import 'package:scribe/src/clients/postgres/table/session/table_session.dart';
import 'package:scribe/src/clients/postgres/table/updates.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/models/json_model.dart';
import 'package:scribe/src/types/scope/system.dart';

/// A table, written by the generator of `scribe_cli` from a function annotated
/// `@database`, whose rows are read and written as its model.
///
/// A route that writes its SQL by hand repeats the owner filter in every
/// query, and the one query that forgets it hands a caller the rows of
/// another account. A typed table writes that filter itself, checks each
/// value against its column before sending it, and refuses at compile time a
/// condition on a column that does not exist or a key of another table.
///
/// Its queries start from [all], [where] and [find], and its writes are
/// [insert], [insertAll], [insertMissing], [upsert], [upsertAll],
/// [updateEach], [deleteEach] and [importAll], each answering a `WriteResult`
/// whose refusal is `invalid`, `denied` or `conflict` rather than a thrown
/// driver error.
///
/// A row travels as JSON both ways, as Postgres writes it with `to_jsonb`
/// and reads it with `jsonb_populate_record`, one key per column; the
/// generated [read] and [write] convert each column to and from its Dart
/// type. A `numeric` column is read as text, so that no digit is lost.
///
/// [K] is the type of the key, an extension type the generator writes, such
/// as `OrderId`: [find] takes nothing else, so an identifier of another
/// table does not compile. [D] is the generated draft, `OrderDraft`, that
/// an insert or an upsert takes: it has no field for a column the database
/// fills, so a row read back, whose fields are never null where the column
/// is not, does not need to pretend otherwise.
///
/// When the table has an [owner] column, every query on it is limited to
/// the rows of the caller of the request, without the route writing the
/// filter: that is what keeps a route from reaching what is not the
/// caller's. Code that serves no account steps past it with
/// `unscoped(system)`, generated for every table that has a filter to lift
/// or that another library may reach, whose `System` a route gets only
/// after proving it is a service or of a role.
///
/// Declaring a table opens nothing; the connection is used when a query
/// runs.
///
/// The table is declared, the generator of `scribe_cli` writes `orderTable`
/// and `Database.orders` from it, and the code queries and writes through
/// that table:
///
/// ```dart
/// @database
/// DatabaseClient orders(DatabaseClientBuilder t) => t..columns((c) => c ...);
///
/// final paid = await orderTable
///     .where((o) => o.status.eq('paid')..total.gt(0))
///     .order((o) => o.createdAt, descending: true)
///     .limit(50)
///     .get();
///
/// final order = await orderTable.find(OrderId(id));
/// await orderTable.insert(
///   OrderDraft(id: OrderId(Identifier.next()), status: 'open', total: 1200),
/// );
/// await orderTable
///     .where((o) => o.id.eq(order!.id))
///     .update((o) => o.status('shipped'));
/// ```
final class TableClient<
  T extends JsonModel,
  K extends Object,
  W extends Where<W>,
  U extends Updates<U>,
  D extends Object
> {
  /// The table of [schema], whose rows [read] reads and [write] writes,
  /// whose typed columns [columns] builds and whose updates [updates]
  /// builds, keyed by the column [key], or by the columns [keys] whose
  /// values [keyValues] reads from a key, and owned through the column
  /// [owner] when given.
  ///
  /// A [watcher], when given, is told of every row inserted, updated or
  /// deleted once its transaction commits, as a reaction is, without taking
  /// the place of the reactions the project declares: the generated code of
  /// a table declared `..realtime()` passes the `TableRealtime` that
  /// announces its changes. The watcher is installed with the reactions, so
  /// the table is built before `Postgres.migrate`, which the tables listed
  /// for the migrations are.
  ///
  /// Throws an [ArgumentError] when a name is not a lowercase identifier,
  /// or when a [watcher] is given to a view or a table whose name is longer
  /// than 51 characters, and a [StateError] for a [watcher] once
  /// `Postgres.migrate` installed the reactions.
  TableClient(
    this.schema, {
    required this.read,
    required this.write,
    required this.columns,
    required this.updates,
    String key = 'id',
    List<String>? keys,
    List<Object?> Function(K key)? keyValues,
    this.owner,
    FutureOr<void> Function(RowChange<T> change)? watcher,
  }) : name = schema.name,
       keys = List.unmodifiable(keys ?? [key]),
       _keyValues = keyValues {
    SqlIdentifier.quote(name);
    this.keys.forEach(columnName);
    if (owner case final column?) columnName(column);
    if (watcher != null) _reactions.watch(watcher);
  }

  /// The table as its model declares it, which `Postgres.verify` compares
  /// with the database.
  final TableSchema schema;

  /// The name of the table.
  final String name;

  /// The function that reads a row of this table from the JSON Postgres
  /// writes.
  final T Function(Map<String, Object?> json) read;

  /// The function that writes a draft as the row JSON
  /// `jsonb_populate_record` reads: every column the draft holds, its
  /// secrets included, and none of those the database fills.
  final Map<String, Object?> Function(D value) write;

  /// A new set of the typed columns of this table.
  final W Function() columns;

  /// A new, empty set of the values an update of this table sets.
  final U Function() updates;

  /// The columns of the primary key, in order: one, or several for a key
  /// of several columns, such as the two references of a join table.
  final List<String> keys;

  /// The function that reads the value of each of [keys] from a key, for a
  /// key of several columns; null for a key of one column, which is its own
  /// value.
  final List<Object?> Function(K key)? _keyValues;

  /// The value of each of [keys] for the key [key], in order.
  List<Object?> keyValues(K key) => _keyValues?.call(key) ?? [key];

  /// The column holding the account a row belongs to, or `null` when the
  /// rows belong to no one in particular.
  final String? owner;

  /// The columns read as text rather than as a JSON number, so that a
  /// `numeric` keeps every digit, read once from the schema.
  late final List<String> textColumns = schema.textColumns;

  /// The condition the rows of this table a caller reads meet, past the
  /// owner filter when [system] is given; null when it reads every row.
  @internal
  Condition? readReach(System? system) =>
      _sessionFor(system).reach(write: false);

  /// The queries of this table without the owner filter, which the
  /// generated `unscoped(system)` of the table answers.
  @internal
  TableSession<T, K, W, U, D> withoutOwnerFilter(System system) =>
      TableSession(this).withoutOwnerFilter(system);

  /// The session of a table read along with a query: under the owner
  /// filter, or past it when the query holds the proof [system], so that a
  /// related table follows the query that reads it.
  TableSession<T, K, W, U, D> _sessionFor(System? system) =>
      system == null ? TableSession(this) : withoutOwnerFilter(system);

  /// Every row the caller may reach.
  Query<T, W, U> get all => TableSession(this).all;

  /// The rows that match every condition [filter] writes.
  FilteredQuery<T, W, U> where(Filter<W> filter) =>
      TableSession(this).where(filter);

  /// The row whose key is [id], or `null`.
  Future<T?> find(K id) => TableSession(this).find(id);

  /// The queries of this table, with the owner filter, for the code that
  /// The generator of `scribe_cli` writes.
  @internal
  TableSession<T, K, W, U, D> get session => TableSession(this);

  /// The JSON of the rows whose [column] holds one of [values], read
  /// without the owner filter with [system] when given.
  ///
  /// For a row of another table read with the rows of this one, which keeps
  /// the owner filter of the query that reads it.
  @internal
  Future<List<Map<String, Object?>>> rowsWhereIn(
    String column,
    List<Object?> values, {
    required System? system,
    Condition? condition,
  }) => _sessionFor(
    system,
  ).all.rowsWhereIn(column, values, also: condition);

  /// How many rows hold each of [values] in [column], also meeting
  /// [condition], under the owner filter or past it with [system].
  @internal
  Future<Map<Object?, int>> countsWhereIn(
    String column,
    List<Object?> values, {
    required System? system,
    Condition? condition,
  }) => _sessionFor(
    system,
  ).all.countsWhereIn(column, values, also: condition);

  /// Writes [value] as a new row, and answers the row as stored.
  Future<WriteResult<T>> insert(D value) => TableSession(this).insert(value);

  /// Writes [values] as new rows in one statement, all or none.
  Future<WriteResult<List<T>>> insertAll(List<D> values) =>
      TableSession(this).insertAll(values);

  /// Writes [value], replacing the row with the same key if it exists.
  Future<WriteResult<T>> upsert(D value) => TableSession(this).upsert(value);

  /// Sets on each row of key `K` the values its function writes, every row
  /// in one statement, and answers how many rows changed.
  Future<WriteResult<int>> updateEach(List<(K, U Function(U o))> changes) =>
      TableSession(this).updateEach(changes);

  /// Writes the rows of [values] whose key or unique value is free, and
  /// answers those written.
  Future<WriteResult<List<T>>> insertMissing(List<D> values) =>
      TableSession(this).insertMissing(values);

  /// Writes [values], replacing the rows with the same key, all or none.
  Future<WriteResult<List<T>>> upsertAll(List<D> values) =>
      TableSession(this).upsertAll(values);

  /// Deletes the rows whose keys are [keys], and answers how many.
  Future<WriteResult<int>> deleteEach(List<K> keys) =>
      TableSession(this).deleteEach(keys);

  /// Writes every row of [values], [batchSize] at a time, all or none,
  /// and answers how many it wrote.
  Future<WriteResult<int>> importAll(
    Iterable<D> values, {
    int batchSize = TableSession.maxBatch,
  }) => TableSession(this).importAll(values, batchSize: batchSize);

  /// Runs [reaction] for each row inserted into this table, once the
  /// transaction that inserted it commits.
  ///
  /// Postgres records the change in the same transaction as the write, so
  /// a row that commits is never missed, whatever code inserted it, and a
  /// row that rolls back runs nothing. The reaction then runs on any
  /// instance, possibly twice and not in the order of the changes, so it
  /// keys on the number of its change; a reaction that throws is tried
  /// again later. Declare it before `Postgres.migrate`, which installs it,
  /// from any function `init` calls:
  ///
  /// ```dart
  /// void orderReactions() {
  ///   orderTable.onCreated((change) => receipts.push(Receipt(change.row.id)));
  /// }
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second reaction to inserts,
  /// a [StateError] once `Postgres.migrate` installed the reactions, and an
  /// [ArgumentError] on a view, a table of the server, or a table whose
  /// name is longer than 51 characters.
  void onCreated(FutureOr<void> Function(CreatedRow<T> change) reaction) =>
      _reactions.onCreated(reaction);

  /// Runs [reaction] for each row of this table updated, once the
  /// transaction that updated it commits.
  ///
  /// An update that sets every column to the value it already has is not
  /// even recorded. The reaction runs as [onCreated] says, and
  /// [UpdatedRow.changed] tells which fields took another value:
  ///
  /// ```dart
  /// orderTable.onUpdated((change) async {
  ///   if (change.changed((o) => o.status)) await notify(change.after);
  /// });
  /// ```
  void onUpdated(FutureOr<void> Function(UpdatedRow<T> change) reaction) =>
      _reactions.onUpdated(reaction);

  /// Runs [reaction] for each row deleted from this table, once the
  /// transaction that deleted it commits.
  ///
  /// The change carries the row as it was, here to remove the file that the
  /// `storage` declaration `invoice` keeps for the order. The reaction runs
  /// as [onCreated] says:
  ///
  /// ```dart
  /// orderTable.onDeleted((change) => invoice.remove([change.row.id]));
  /// ```
  void onDeleted(FutureOr<void> Function(DeletedRow<T> change) reaction) =>
      _reactions.onDeleted(reaction);

  /// The reactions declared on this table, created at the first one.
  TableReactions<T> get _reactions =>
      Reactions.of(name, schema, read, textColumns);
}
