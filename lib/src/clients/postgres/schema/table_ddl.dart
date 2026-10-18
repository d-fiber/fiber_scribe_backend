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

part of 'table_schema.dart';

/// The statements a [TableSchema] implies: the table and its types, its
/// indexes, its history trigger and its row-level security.
///
/// A schema describes a table; writing the SQL of that description is a
/// subject of its own, read by a migration, by `Postgres.verify` to close
/// a difference, and by the tests that copy a table. Kept apart, the
/// descriptor stays a list of fields, and each statement reads the
/// descriptor rather than being one more of its fields.
///
/// Every name it writes is quoted with [SqlIdentifier], which throws an
/// [ArgumentError] on a name that is not a lower-case identifier; the
/// conditions the declaration wrote are copied as they are. The schema forwards
/// its public getters here, so a caller writes `schema.createSql`:
///
/// ```dart
/// TableDdl(noteTable.schema).createSql; // CREATE TABLE "notes" (...);...
/// ```
final class TableDdl {
  /// The statements of [schema].
  const TableDdl(this.schema);

  /// The schema whose statements this writes.
  final TableSchema schema;

  /// The constraints of the exclusions of [schema], as lines of
  /// `CREATE TABLE`.
  ///
  /// Each is an `EXCLUDE USING gist`; an equality on a plain column needs
  /// the extension `btree_gist`, which [createSql] creates first.
  ///
  /// ```dart
  /// // EXCLUDE USING gist ("room_id" WITH =, "slot" WITH &&)
  /// ```
  List<String> get exclusionSql => [
    for (final (equal, overlap) in schema.exclusions)
      'EXCLUDE USING gist (${[for (final column in equal) '${SqlIdentifier.quote(column)} WITH =', '${SqlIdentifier.quote(overlap)} WITH &&'].join(', ')})',
  ];

  /// The call of the history function, as the trigger writes it, which the
  /// audit check finds at the end of the trigger Postgres holds.
  ///
  /// ```dart
  /// // __audit_row__('id', 'password_hash')
  /// ```
  String get auditCall {
    final arguments = [
      for (final argument in schema.auditArguments) SqlLiteral.quote(argument),
    ];
    return '__audit_row__(${arguments.join(', ')})';
  }

  /// The statement that creates the trigger that writes the history of
  /// the table, after each insert, update and delete of a row.
  String get auditSql =>
      'CREATE TRIGGER ${SqlIdentifier.quote(schema.auditTrigger)} AFTER '
      'INSERT OR UPDATE OR DELETE ON ${SqlIdentifier.quote(schema.name)} '
      'FOR EACH ROW EXECUTE FUNCTION $auditCall;';

  /// The statement that creates the index [column] leads, the owner's, the
  /// expiry's or one the declaration names: without it, a read that filters
  /// on the column scans the table.
  ///
  /// The index of the column of `TableSchema.expiry`, when the column is
  /// nullable and leads for nothing else, keeps only the rows whose column
  /// is set, `WHERE "deleted_at" IS NOT NULL`: those are the rows that can
  /// expire, often few beside the rows still alive, and the purge compares
  /// the column with a date, which the partial index serves.
  ///
  /// The index is named `<table>_<column>`, cut by [SqlIdentifier.bounded]
  /// when that passes the 63 bytes Postgres keeps, as a long table and a
  /// long column together can.
  ///
  /// ```dart
  /// // CREATE INDEX "notes_owner_id" ON "notes" ("owner_id");
  /// // CREATE INDEX "teams_deleted_at" ON "teams" ("deleted_at") WHERE "deleted_at" IS NOT NULL;
  /// ```
  String ownerIndexSql(String column) {
    final quoted = SqlIdentifier.quote(column);
    final partial = _expiresOnly(column) ? ' WHERE $quoted IS NOT NULL' : '';
    return 'CREATE INDEX ${SqlIdentifier.quote(SqlIdentifier.bounded('${schema.name}_$column'))} ON '
        '${SqlIdentifier.quote(schema.name)} ($quoted)$partial;';
  }

  /// Whether [column] is the nullable column of `TableSchema.expiry` and no
  /// other read filters on it, so that its index may leave out the rows
  /// where it is null.
  bool _expiresOnly(String column) {
    if (schema.expiry?.$1 != column || column == schema.scopeColumn) {
      return false;
    }
    final found = schema.columns
        .where((candidate) => candidate.name == column)
        .firstOrNull;
    return found != null &&
        !found.notNull &&
        !found.indexed &&
        found.references == null;
  }

  /// The statements that put the row-level security of an owned or shared
  /// table on [table], the table of [schema] or a copy of it; empty for a
  /// table that belongs to no one.
  ///
  /// The policy lets a row through when the setting `fiber.scope` is
  /// `system`, or when the owner column equals `fiber.owner`, or, for a
  /// shared table, when the group is one `fiber.owner` is a member of; both
  /// settings are set by the Postgres driver for the transaction of each
  /// statement. `fiber.owner` is cast to the type of the column it is
  /// compared with ([ScopeSetting.matchSql]), so the index of the owner or
  /// of the member serves the policy. `FORCE` applies it to the owner of
  /// the table too, the role the server connects as.
  ///
  /// Each policy of the schema is one more permissive policy, `grant_1`
  /// onward, which Postgres adds to the first with an OR.
  ///
  /// ```dart
  /// // CREATE POLICY owner_scope ON "notes" USING (current_setting('fiber.scope', true) = 'system'
  /// //   OR "owner_id" = nullif(current_setting('fiber.owner', true), '')::uuid) WITH CHECK (...);
  /// ```
  String rowSecuritySql([String? table]) =>
      _rowSecuritySql(table ?? SqlIdentifier.quote(schema.name));

  /// The statements of [rowSecuritySql] on [table] with the owner or the
  /// member compared as text ([ScopeSetting.textMatchSql]), the policies of
  /// a database migrated before the comparison in the type of the column.
  ///
  /// `Postgres.verify` puts them on a copy of the table to recognize such a
  /// database, which it accepts with a warning rather than stopping its
  /// server: the policies keep the same rows, only through a scan of the
  /// table.
  String textRowSecuritySql(String table) =>
      _rowSecuritySql(table, asText: true);

  /// The statements of [rowSecuritySql] on [table], a quoted name, with the
  /// owner or the member compared as text when [asText].
  String _rowSecuritySql(String table, {bool asText = false}) {
    if (!schema.guarded || schema.view != null) return '';
    final system = "${ScopeSetting.scope.currentSql} = 'system'";
    String reach({required bool write}) =>
        switch (_reachSql(write: write, asText: asText)) {
          final reach? => '$system OR $reach',
          null => system,
        };
    final split = schema.members?.role != null;
    final read = reach(write: false);
    final written = reach(write: true);
    const policy = TableSchema.policy;
    return [
      'ALTER TABLE $table ENABLE ROW LEVEL SECURITY;',
      'ALTER TABLE $table FORCE ROW LEVEL SECURITY;',
      if (split) ...[
        'CREATE POLICY $policy ON $table FOR SELECT USING ($read);',
        'CREATE POLICY ${policy}_write ON $table USING ($written) WITH CHECK ($written);',
      ] else
        'CREATE POLICY $policy ON $table USING ($read) WITH CHECK ($read);',
      for (final (index, grant) in schema.policies.indexed)
        grant.createSql(table, TableSchema.grantName(index)),
    ].join('\n');
  }

  /// The statements that create the types the table uses, then the table,
  /// to copy into a migration; for a view, the view and, materialized, the
  /// unique index of its key that lets it refresh without locking reads.
  ///
  /// After the table come, in order: the indexes of the leading columns
  /// that nothing else leads, the declared indexes, the soft cascades, the
  /// history trigger when audited, and the row-level security when
  /// guarded. The statements are separated by newlines and each ends with
  /// a semicolon; they create, and never drop or alter.
  String get createSql {
    if (schema.view case final view?) return _viewSql(view);
    final keys = [
      for (final key in schema.primaryKey) SqlIdentifier.quote(key),
    ];
    final lines = [
      for (final column in schema.columns)
        keys.length == 1 && column.primary
            ? '${column.definition} PRIMARY KEY'
            : column.definition,
      if (keys.length > 1) 'PRIMARY KEY (${keys.join(', ')})',
      for (final key in schema.foreignKeys) key.sql,
      for (final check in schema.checks) 'CHECK ($check)',
      ...exclusionSql,
    ];
    return [
      if (schema.exclusions.any((exclusion) => exclusion.$1.isNotEmpty))
        'CREATE EXTENSION IF NOT EXISTS btree_gist;',
      for (final type in schema.enums) type.createSql,
      for (final type in schema.composites) type.createSql,
      'CREATE TABLE ${SqlIdentifier.quote(schema.name)} (\n  ${lines.join(',\n  ')}\n);',
      for (final column in _ownIndexes) ownerIndexSql(column),
      for (final index in schema.indexes) index.createSql(schema.name),
      for (final cascade in schema.softCascades) cascade.createSql,
      if (schema.audited) auditSql,
      if (schema.guarded) rowSecuritySql(),
    ].join('\n');
  }

  /// The statements that create the view [view], which reads with the
  /// rights of its caller; for a materialized view with a key, also the
  /// unique index that `REFRESH ... CONCURRENTLY` needs, named `<view>_key`
  /// and cut by [SqlIdentifier.bounded] past 63 bytes.
  String _viewSql(ViewSchema view) {
    final quoted = SqlIdentifier.quote(schema.name);
    if (!view.materialized) {
      return 'CREATE VIEW $quoted WITH (security_invoker = true) AS ${view.sql};';
    }
    final keys = [
      for (final key in schema.primaryKey) SqlIdentifier.quote(key),
    ];
    final create = 'CREATE MATERIALIZED VIEW $quoted AS ${view.sql};';
    if (keys.isEmpty) return create;
    final index = SqlIdentifier.quote(
      SqlIdentifier.bounded('${schema.name}_key'),
    );
    return '$create\nCREATE UNIQUE INDEX $index ON $quoted (${keys.join(', ')});';
  }

  /// The leading columns of [schema] that no key, unique column or declared
  /// index already leads, which [createSql] gives an index of their own.
  List<String> get _ownIndexes {
    final led = {
      ?schema.primaryKey.firstOrNull,
      for (final column in schema.columns)
        if (column.unique) column.name,
      for (final index in schema.indexes) index.columns.first.$1,
    };
    return [
      for (final column in schema.leadingColumns)
        if (!led.contains(column)) column,
    ];
  }

  /// The SQL that a row reached by `fiber.owner` meets, to read or to
  /// write when [write], or null for a table that belongs to no one; with
  /// [asText], the owner or the member is compared as text.
  ///
  /// The owner column is compared in its own type, which [schema] gives;
  /// an owner absent from the columns throws a [StateError].
  String? _reachSql({required bool write, bool asText = false}) {
    if (schema.owner case final column?) {
      if (asText) return ScopeSetting.owner.textMatchSql(column);
      final type = schema.columns
          .firstWhere((candidate) => candidate.name == column)
          .catalogType;
      return ScopeSetting.owner.matchSql(column, type);
    }
    return schema.members?.reachSql(write: write, asText: asText);
  }
}
