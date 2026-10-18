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

/// A table, a view or a composite type declared in a cascade, from which
/// the generator of `scribe_cli` writes the model class and its Postgres
/// code.
library;

import 'package:scribe/src/capabilities/storage/database/columns_builder.dart';
import 'package:scribe/src/capabilities/storage/database/declaration/access.dart';
import 'package:scribe/src/capabilities/storage/database/declaration/index_where.dart';
import 'package:scribe/src/capabilities/storage/database/declaration/rule.dart';
import 'package:scribe/src/clients/postgres/schema/on_change.dart';

/// A function annotated `@database`, which a `Ref`, a `Members` or a
/// `foreignKey` names to point at the table it declares.
typedef TableDeclaration = DatabaseClient Function(DatabaseClientBuilder t);

/// A table, a view or a composite type of Postgres as its function
/// annotated `@database` returns it, which has no member.
///
/// Every capability is declared the same way, a function that receives the
/// builder of its capability and returns its client, and the type of the
/// return is what the code of the project holds. A table is the exception
/// in one respect: the generator of `scribe_cli` reads its declaration in
/// the source and never runs it, so no [DatabaseClient] exists at run
/// time, and the routes query the table the generator writes,
/// `Database.todos`, a `TableClient` of the model. A member here would be
/// one a project could call on nothing, so there is none: the type only
/// closes the declaration, whose sections are those of
/// [DatabaseClientBuilder].
///
/// ```dart
/// @database
/// DatabaseClient todos(DatabaseClientBuilder t) => t
///   ..columns((c) => c..uuid('id', primary: true)..text('title'));
///
/// final todo = await Database.todos.find(id);
/// ```
final class DatabaseClient {
  /// The declaration closed, which only [DatabaseClientBuilder.new]
  /// builds.
  DatabaseClient._();
}

/// The sections of a table, a view or a composite type of Postgres,
/// declared in a cascade: its columns, its indexes, its rules, who reaches
/// its rows and how long they live.
///
/// A model written by hand repeats each column three times, in its field, in
/// its schema and in its JSON, plus a constructor. A [DatabaseClientBuilder]
/// says only what the table is, and the generator of `scribe_cli` writes the rest
/// in the project's `lib/gen/capabilities/database.dart`: the model class,
/// named after the function in the singular (`todos` gives `Todo`, `orderItems`
/// gives `OrderItem`), with a documented field per column, the type of its key
/// (`TodoId`), its draft (`TodoDraft`), its typed columns and setters, its
/// table with its schema as data, and the static member of the class `Database`
/// that the routes query, `Database.todos`. Nothing of the declaration is read
/// at run time: the generated code holds the schema as a `TableSchema` value.
///
/// A project declares a table as a top-level function annotated
/// `@database`, which receives this builder, configures it by cascade and
/// returns it as the [DatabaseClient] it is.
/// The name of the function names the table in snake case (`orderItems`
/// gives `order_items`) unless [tableName] says otherwise. The generator
/// reads the declaration in the source and never runs it, so every value is
/// written out, or names a constant: a string, a number, a `Default`, a
/// `Check`, a function annotated `@database`. A computed value is reported
/// with its file and its line. Like every method of this class, a section
/// only declares: it does nothing when called, and exists so that the
/// declaration compiles and the editor completes it. `scribe dev` writes the
/// generated file again at each change, `scribe build` before it copies the
/// project, and `scribe generate` on demand.
///
/// [view] and [materializedView] make the function declare a view, read
/// with the same typed columns and never written, and [compositeType] a
/// composite type, the value of a `composite` column of another table.
///
/// ```dart
/// @database
/// DatabaseClient todos(DatabaseClientBuilder t) => t
///   ..columns(
///     (c) => c
///       ..uuid('id', primary: true, defaultsTo: Default.uuid)
///       ..uuid('ownerId', owner: true, references: Ref(accounts, onDelete: OnChange.cascade))
///       ..text('title', check: Check.notBlank)
///       ..boolean('done', defaultsTo: false)
///       ..timestamptz('createdAt', defaultsTo: Default.now),
///   )
///   ..index(['ownerId', 'createdAt'], descending: ['createdAt'])
///   ..audited(keep: const Duration(days: 365));
///
/// final todo = await Database.todos.find(id);
/// ```
final class DatabaseClientBuilder extends DatabaseClient {
  /// An empty declaration, for the signature of a declaring function: the
  /// generator reads the cascade and never builds one.
  DatabaseClientBuilder() : super._();

  /// Declares the columns [build] lists, in the order of the model's
  /// fields.
  ///
  /// A table and a view need exactly one call, a table at least one column
  /// with `primary: true`.
  void columns(ColumnsBuilder Function(ColumnsBuilder c) build) {}

  /// Names the table [name] in Postgres, in place of the name of the
  /// function in snake case.
  ///
  /// It keeps the name of a table that exists already, such as a table of
  /// scribe itself, `__storage_objects__`, which no function can be named
  /// after; the model is still named after the function.
  void tableName(String name) {}

  /// Makes this a view of the query [sql], computed at each read.
  ///
  /// A report, a total per account or a join read on every page is written
  /// once in SQL and read with the typed columns of the model, rather than
  /// as untyped rows of `Database.unscopedSql`. The view is created
  /// `WITH (security_invoker = true)`, so the row-level security of the
  /// tables it reads applies to the caller of the query. Its columns are
  /// those of the query, which nothing checks; it is never written, and
  /// holds no owner, reference, index, rule, policy, history or expiry.
  ///
  /// ```dart
  /// @database
  /// DatabaseClient orderTotals(DatabaseClientBuilder t) => t
  ///   ..view('SELECT owner_id, count(*)::int AS orders FROM orders GROUP BY owner_id')
  ///   ..columns((c) => c
  ///     ..uuid<CustomerId>('ownerId', primary: true)
  ///     ..integer('orders'));
  /// ```
  void view(String sql) {}

  /// Makes this a materialized view of the query [sql], whose rows Postgres
  /// holds and computes again on `refresh(system)`.
  ///
  /// A materialized view holds no row-level security, so it is read only
  /// past the owner filter, through `unscoped(system)`.
  void materializedView(String sql) {}

  /// Makes this a composite type of Postgres, a value of several fields
  /// that belongs to its row, such as a postal address, rather than a table.
  ///
  /// The type is named after the function, and its model too: `address`
  /// gives the type `address` and the model `Address`, which a column of
  /// another table holds with `..composite<Address>('home')`. Its columns
  /// are its fields, in order; it has no key and no other section.
  void compositeType() {}

  /// Declares an index on the [columns], by their field names, in order,
  /// [descending] the ones listed there, over the rows that meet [where]
  /// when given, refusing two rows with the same values when [unique].
  ///
  /// A read that filters on two columns, or keeps the rows not deleted,
  /// scans the table without the index that matches it. `createSql` creates
  /// the index, and `DatabaseCapability.verify` refuses to start on a
  /// database that lacks an index of the same shape, whatever its name.
  ///
  /// ```dart
  /// ..index(['ownerId', 'createdAt'], descending: ['createdAt'])
  /// ..index(['email'], unique: true, where: IndexWhere.isNull('deletedAt'))
  /// ```
  void index(
    List<String> columns, {
    List<String> descending = const [],
    bool unique = false,
    IndexWhere? where,
  }) {}

  /// Declares the [columns], by their field names, unique together over the
  /// rows that meet [where] when given.
  ///
  /// A slug is unique for its owner, not across the table, and an index
  /// written for it reads as a matter of speed when it is a rule. A second
  /// row with the same values is a `conflict` failure.
  ///
  /// ```dart
  /// ..unique(['ownerId', 'slug'], where: IndexWhere.isNull('deletedAt'))
  /// ```
  void unique(List<String> columns, {IndexWhere? where}) {}

  /// Refuses a row whose range column [overlap] overlaps the range of
  /// another row with the same values in the columns of [sameAs].
  ///
  /// Two bookings of one room for the same hour each pass every rule alone,
  /// and a check in the code between a read and a write lets two requests at
  /// once both book it. Through an `EXCLUDE USING gist` constraint, Postgres
  /// refuses the row whatever writes it, and the write is a `conflict`
  /// failure. A null range or a null value in [sameAs] overlaps nothing.
  /// Comparing [sameAs] in a gist index takes the `btree_gist` extension,
  /// which `createSql` creates, so the role of the server owns the database
  /// or holds `CREATE` on it.
  ///
  /// ```dart
  /// ..exclude('slot', sameAs: ['roomId'])
  /// ```
  void exclude(String overlap, {List<String> sameAs = const []}) {}

  /// Declares a foreign key from the [columns], by their field names, to
  /// the key of several columns of the table [table] declares, in the order
  /// of that key.
  ///
  /// A row that hangs off a row of a join table, such as a note on a
  /// favorite, must not outlive it nor name a pair that does not exist, and
  /// one column cannot hold a key of two. The generator refuses a count or a
  /// type that does not match the key; `createSql` writes the constraint and
  /// an index that serves it, and `DatabaseCapability.verify` checks both.
  ///
  /// ```dart
  /// ..foreignKey(['customerId', 'articleId'], favorites, onDelete: OnChange.cascade)
  /// ```
  void foreignKey(
    List<String> columns,
    TableDeclaration table, {
    OnChange onDelete = OnChange.noAction,
    OnChange onUpdate = OnChange.noAction,
  }) {}

  /// Adds the [rule] between several columns of a row, a `CHECK` of the
  /// table.
  ///
  /// ```dart
  /// ..rule(Rule.before('startsAt', 'endsAt'))
  /// ```
  void rule(Rule rule) {}

  /// Grants the rows that meet [where], or all of them, to [grantee] to
  /// read.
  ///
  /// An owner column keeps each row to its account, which is right for an
  /// order and wrong for a post that everyone reads once published. The
  /// owner of a row, or a member of its group, keeps reaching it, and each
  /// grant adds the rows it covers; a table with grants and no owner is
  /// reached only through them. Each grant is written twice, as a condition
  /// of the queries and as a policy of the row-level security, which
  /// `DatabaseCapability.verify` compares.
  ///
  /// ```dart
  /// ..readableBy(Grantee.anyone, where: PolicyWhere.isTrue('published'))
  /// ```
  void readableBy(Grantee grantee, {PolicyWhere? where}) {}

  /// Grants the rows that meet [where], or all of them, to [grantee] to read
  /// and to write: insert, update and delete. A row written must still meet
  /// [where] afterwards.
  ///
  /// ```dart
  /// ..writableBy(Grantee.role('admin'))
  /// ```
  void writableBy(Grantee grantee, {PolicyWhere? where}) {}

  /// Keeps the history of the changes of the rows, each for [keep], or for
  /// good when it is null.
  ///
  /// A question such as who changed this order, and what it was before, has
  /// no answer once the row is overwritten. A trigger writes each insert,
  /// update and delete to `__audit__`: the account of the caller, or that
  /// the code ran past the owner filter, the row before and after, and the
  /// time. A secret column is left out of both, an encrypted one stays
  /// encrypted. The generated `history(key, system)` reads it, newest first,
  /// and `Database.purgeExpired` removes the changes older than [keep].
  ///
  /// ```dart
  /// ..audited(keep: const Duration(days: 365))
  /// ```
  void audited({Duration? keep}) {}

  /// Removes for good each row whose time column [from] is older than
  /// [after], when `Database.purgeExpired` runs, which the project calls from
  /// a cron.
  ///
  /// A table of codes, of logs or of rows deleted softly grows without end,
  /// and the personal data in it outlives the reason it was kept, which the
  /// GDPR forbids. A row whose [from] is null never expires; the removal goes
  /// past the owner filter and follows the foreign keys as a delete does.
  ///
  /// ```dart
  /// ..expires(const Duration(days: 30), from: 'deletedAt')
  /// ```
  void expires(Duration after, {required String from}) {}

  /// Sends each row created, updated or deleted to the clients that follow
  /// it, on the topic of its [key], and on the topic of the whole table when
  /// no [key] is given.
  ///
  /// A route that publishes after each write by hand misses the writes made
  /// by a webhook, a cron or `unscopedSql`, and announces a write that then
  /// rolls back. The change is announced from the outbox of the reactions
  /// instead, once its transaction commits, whatever code made it, and a
  /// `Subscription` returns the generated `topic` of the table, `todos` or
  /// `todos:<id>` without [key], `comments:<todoId>` with `key: 'todoId'`.
  /// An event is `{"change", "kind", "primaryKey", "row"}`; the client keeps,
  /// for each row, the event of the highest `change`, and reads from a route
  /// a row too large for an event, which then comes without `row`.
  ///
  /// A table whose rows not every caller reads, with an owner, a group or a
  /// grant, needs a [key], since its whole topic would carry every row to
  /// anyone following it; the `Subscription` that returns the topic of a
  /// key checks that its caller may read the rows of that key. Each change
  /// of such a table is read again under the rights of each follower, who
  /// receives the row as it reads it, or `left` once it no longer does. A
  /// secret column never travels in an event. The generator refuses a
  /// [key] that is not a column, a secret, encrypted or restricted column,
  /// a table without [key] whose own key has several columns, and a view.
  ///
  /// With [replay], the events are kept that long, at most ten thousand, so
  /// that a client that connects again receives the changes it missed
  /// before the new ones, instead of reading the state again; a client
  /// further behind, or one that missed changes made while nobody followed
  /// the table, receives a `gap` and reads the state again.
  ///
  /// ```dart
  /// ..realtime()                       // todos and todos:<id>
  /// ..realtime(key: 'ownerId')         // orders:<ownerId>
  /// ..realtime(key: 'ownerId', replay: const Duration(hours: 72))
  /// ```
  void realtime({String? key, Duration? replay}) {}
}
