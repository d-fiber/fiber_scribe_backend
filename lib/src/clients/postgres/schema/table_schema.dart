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

import 'package:meta/meta.dart';
import 'package:scribe/src/clients/postgres/protection/owner/scope_setting.dart';
import 'package:scribe/src/clients/postgres/schema/column_schema.dart';
import 'package:scribe/src/clients/postgres/schema/foreign_key.dart';
import 'package:scribe/src/clients/postgres/schema/index_schema.dart';
import 'package:scribe/src/clients/postgres/schema/membership_schema.dart';
import 'package:scribe/src/clients/postgres/schema/on_change.dart';
import 'package:scribe/src/clients/postgres/schema/policy_schema.dart';
import 'package:scribe/src/clients/postgres/schema/soft_cascade.dart';
import 'package:scribe/src/clients/postgres/schema/type_schema.dart';
import 'package:scribe/src/clients/postgres/schema/view_schema.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/clients/postgres/sql/sql_literal.dart';

part 'table_ddl.dart';

/// A table as its `@database` function declares it, written by the
/// generator of `scribe_cli`, which `Postgres.verify` compares with the
/// database and which writes the statements that create it.
///
/// The declaration is the single description of a table. Without a schema
/// read from it, the columns, keys, indexes and row-level security would be
/// written a second time by hand in each migration, and nothing would
/// notice the day the two drift apart. With it, `Postgres.verify` refuses
/// to start on a database that differs from the declarations, and prints
/// the SQL that would close each difference. It is the only form the
/// schema takes at run time: nothing reads the declaration itself once the
/// server is compiled.
///
/// It is plain data, built at compile time by the generated code, along
/// with the SQL it implies, which [TableDdl] writes: [createSql] for a
/// migration, [rowSecuritySql] for the policies of an owned, shared or
/// granted table, [auditSql] for the history trigger, and [softCascades]
/// for the soft deletes carried to referencing tables. Every name it writes is quoted with [SqlIdentifier],
/// which throws an [ArgumentError] on a name that is not a lower-case
/// identifier. The conditions it carries ([checks], the `where` of an
/// index, the query of a [view]) are SQL the declaration wrote, copied as they
/// are.
///
/// Nobody writes one by hand: the generator of `scribe_cli` passes it to the
/// generated `TableClient`, and the generated server registers every one
/// with the migrations of the project. A small one reads:
///
/// ```dart
/// const schema = TableSchema('notes', [
///   ColumnSchema(
///     name: 'id',
///     sqlType: 'uuid',
///     catalogType: 'uuid',
///     notNull: true,
///     primary: true,
///   ),
///   ColumnSchema(
///     name: 'owner_id',
///     sqlType: 'uuid',
///     catalogType: 'uuid',
///     notNull: true,
///   ),
/// ], owner: 'owner_id');
///
/// print(schema.createSql); // CREATE TABLE "notes" (...), its index, its policy
/// ```
@immutable
final class TableSchema {
  /// The table [name] of [columns], using [enums] and [composites].
  ///
  /// Every other argument is optional and describes nothing when left out:
  /// no owner, no group, no index, policy, key, check or exclusion beyond
  /// those of the columns, a table rather than a view, no history, no expiry.
  const TableSchema(
    this.name,
    this.columns, {
    this.enums = const [],
    this.composites = const [],
    this.owner,
    this.members,
    this.indexes = const [],
    this.policies = const [],
    this.foreignKeys = const [],
    this.checks = const [],
    this.exclusions = const [],
    this.view,
    this.audited = false,
    this.auditKeep,
    this.expiry,
    this.version,
    this.changedAt,
    this.deletedAt,
  });

  /// The name of the table or view, as Postgres knows it, unquoted.
  final String name;

  /// The columns, in the order of the declaration, which is the
  /// order `CREATE TABLE` writes them in.
  final List<ColumnSchema> columns;

  /// The enums its columns use, created by [createSql] before the table.
  final List<EnumSchema> enums;

  /// The composite types its columns use, created by [createSql] before the
  /// table.
  final List<CompositeSchema> composites;

  /// The column holding the account a row belongs to, or null for a table
  /// that belongs to no one, which has no row-level security.
  final String? owner;

  /// How the rows are shared among the members of a group, or null for a
  /// table that is not shared; never set with [owner].
  final MembershipSchema? members;

  /// The indexes of several columns, or partial, the declaration lists.
  final List<IndexSchema> indexes;

  /// The grants of rows to callers other than their owner the declaration
  /// lists.
  final List<PolicySchema> policies;

  /// The foreign keys of several columns the declaration lists.
  final List<CompositeForeignKey> foreignKeys;

  /// The SQL conditions of the rules between several columns the
  /// declaration lists, each a `CHECK` of the table, such as
  /// `"starts_at" < "ends_at"`.
  final List<String> checks;

  /// The rows that may not overlap, each the columns compared for equality
  /// and the range column compared for overlap.
  ///
  /// `([room_id], slot)` refuses two bookings of one room whose slots
  /// overlap; an empty list of columns refuses any two overlapping rows.
  final List<(List<String>, String)> exclusions;

  /// The query of the view this schema describes, or null for a table.
  final ViewSchema? view;

  /// The constraints of [exclusions], as lines of `CREATE TABLE`, which
  /// [TableDdl.exclusionSql] writes.
  List<String> get exclusionSql => _ddl.exclusionSql;

  /// Whether a trigger writes the history of each row to `__audit__`, from
  /// the `audited` of the declaration.
  final bool audited;

  /// How long a change of a row stays in the history, or null for good.
  ///
  /// `Postgres.purgeExpired` removes the older lines of `__audit__`; without
  /// its cron, nothing does.
  final Duration? auditKeep;

  /// The column a row expires from and how long it lives past it, or null
  /// for rows that never expire.
  ///
  /// `Postgres.purgeExpired` deletes the rows whose column is older than
  /// the duration; a row whose column is null never expires.
  final (String, Duration)? expiry;

  /// The name of the trigger that writes the history of this table,
  /// `<table>_audit` cut to the 63 bytes of a Postgres name.
  String get auditTrigger => SqlIdentifier.bounded('${name}_audit');

  /// The arguments of the history function: the key columns, then each
  /// secret column, which the function leaves out of the history.
  List<String> get auditArguments => [
    ...primaryKey,
    for (final column in columns)
      if (column.secret) column.name,
  ];

  /// The call of the history function, as the trigger writes it, which the
  /// audit check finds at the end of the trigger Postgres holds; see
  /// [TableDdl.auditCall].
  String get auditCall => _ddl.auditCall;

  /// The statement that creates the trigger that writes the history of
  /// this table; see [TableDdl.auditSql].
  String get auditSql => _ddl.auditSql;

  /// The names of the columns of the primary key, in the order of the
  /// columns; empty for a view without a key.
  List<String> get primaryKey => [
    for (final column in columns)
      if (column.primary) column.name,
  ];

  /// The `numeric` columns, which every read takes as text rather than as
  /// a JSON number, so that no digit is lost.
  List<String> get textColumns => [
    for (final column in columns)
      if (column.catalogType.startsWith('numeric')) column.name,
  ];

  /// The SQL this schema implies, written on demand.
  TableDdl get _ddl => TableDdl(this);

  /// Whether the rows of this table are kept from some callers: it has an
  /// owner, is shared, declares policies, or is a materialized view, which
  /// Postgres reads without row-level security.
  ///
  /// A guarded table runs each statement with the settings of the caller,
  /// and makes `Postgres.verify` check that the server's role does not
  /// bypass row-level security.
  bool get guarded =>
      scopeColumn != null ||
      policies.isNotEmpty ||
      (view?.materialized ?? false);

  /// The SQL condition under which the caller of the statement reads
  /// [column], whose readers are limited: code past the owner filter, the
  /// owner of the row or a member of its group, or one of the readers.
  ///
  /// A read wraps the value in `CASE WHEN` this condition, so another
  /// caller receives null. Throws a [TypeError] when [column] has no
  /// [ColumnSchema.readers].
  String readableSql(ColumnSchema column) {
    final parts = [
      "${ScopeSetting.scope.currentSql} = 'system'",
      ?_ddl._reachSql(write: false),
      column.readers!.conditionSql,
    ];
    return parts.join(' OR ');
  }

  /// The name of the policy [index] of [policies] in Postgres, counted from
  /// one.
  ///
  /// ```dart
  /// TableSchema.grantName(0); // 'grant_1'
  /// ```
  static String grantName(int index) => 'grant_${index + 1}';

  /// The column that counts the writes of a row, which every update scribe
  /// writes adds one to, or null.
  final String? version;

  /// The column every update scribe writes sets to `now()`, or null.
  final String? changedAt;

  /// The column that marks a row deleted, which reads and updates leave
  /// out, or null for a table whose deletes remove the row.
  final String? deletedAt;

  /// The column a read is filtered on, the owner or the group, or null for
  /// a table that belongs to no one.
  String? get scopeColumn => owner ?? members?.column;

  /// The name of the policy that keeps an owned or shared table to the rows
  /// its caller reaches; on a shared table with roles, `owner_scope_write`
  /// is the policy of its writes.
  static const String policy = 'owner_scope';

  /// The statement that creates the index [column] leads, partial for the
  /// nullable column of [expiry] alone; see [TableDdl.ownerIndexSql].
  String ownerIndexSql(String column) => _ddl.ownerIndexSql(column);

  /// The soft cascades of this table: one per column that references a
  /// table that deletes softly, with a delete that cascades, when this
  /// table deletes softly too.
  List<SoftCascade> get softCascades => [
    if (deletedAt case final mark?)
      for (final column in columns)
        if (column.references case final ForeignKey reference
            when reference.onDelete == OnChange.cascade &&
                reference.parentDeletedAt != null)
          SoftCascade(
            child: name,
            reference: column.name,
            childDeletedAt: mark,
            childChangedAt: changedAt,
            childVersion: version,
            parent: reference.table,
            parentKey: reference.column,
            parentDeletedAt: reference.parentDeletedAt!,
          ),
  ];

  /// The columns that lead an index for the reads that filter on them: the
  /// owner or the group, the ones declared indexed, each one that
  /// references another table, which `include` and a cascade read by, and
  /// the column of [expiry], which `Postgres.purgeExpired` deletes by.
  List<String> get leadingColumns => view != null
      ? const []
      : {
          ?scopeColumn,
          for (final column in columns)
            if (column.indexed || column.references != null) column.name,
          ?expiry?.$1,
        }.toList(growable: false);

  /// The statements that put the row-level security of an owned or shared
  /// table on [table], this table or a copy of it; see
  /// [TableDdl.rowSecuritySql].
  String rowSecuritySql([String? table]) => _ddl.rowSecuritySql(table);

  /// The statements of [rowSecuritySql] on [table] with the owner or the
  /// member compared as text; see [TableDdl.textRowSecuritySql].
  String textRowSecuritySql(String table) => _ddl.textRowSecuritySql(table);

  /// The statements that create the types this table uses, then the table,
  /// to copy into a migration; see [TableDdl.createSql].
  String get createSql => _ddl.createSql;
}
