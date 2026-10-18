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
import 'package:scribe/src/clients/postgres/schema/on_change.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';

/// A foreign key, from a column to a column of another table, written by
/// the generator of `scribe_cli` from the `Ref` of a column.
///
/// A reference that only the code knows about lets a row point at a row
/// that no longer exists. Declared on the column, it makes Postgres refuse
/// the orphan, and the delete of the row pointed at follows [onDelete].
///
/// It holds the table and key column pointed at and the two actions. When
/// the table pointed at deletes softly, it also holds [parentDeletedAt],
/// from which `TableSchema.softCascades` carries a soft delete with
/// [OnChange.cascade] to the rows that reference it.
///
/// The generated code sets it on `ColumnSchema.references`:
///
/// ```dart
/// const ForeignKey('__accounts__', 'id', onDelete: OnChange.cascade);
/// // REFERENCES "__accounts__" ("id") ON DELETE CASCADE
/// ```
@immutable
final class ForeignKey {
  /// A reference to [column] of [table], whose actions are `NO ACTION`
  /// unless given.
  const ForeignKey(
    this.table,
    this.column, {
    this.onDelete = OnChange.noAction,
    this.onUpdate = OnChange.noAction,
    this.parentDeletedAt,
  });

  /// The table pointed at, by its name in Postgres.
  final String table;

  /// The column that marks a row of [table] deleted, when [table] deletes
  /// softly and a delete cascades here, or null: a row marked deleted then
  /// marks the rows that reference it, and a row restored restores them.
  final String? parentDeletedAt;

  /// The column of [table] pointed at, its primary key, or the unique column
  /// the reference names.
  final String column;

  /// What a delete of the row pointed at does to this one, `NO ACTION` by
  /// default.
  final OnChange onDelete;

  /// What a change of the key pointed at does to this one, `NO ACTION` by
  /// default.
  final OnChange onUpdate;
}

/// A foreign key of several columns, to the key of several columns of
/// another table, written by the generator of `scribe_cli` from the
/// `foreignKeys` of a table of `scribe.yaml`.
///
/// A table keyed by two columns can only be referenced by both at once,
/// since two single-column keys would accept a pair that exists nowhere.
///
/// It is a constraint of the table rather than of a column: [sql] writes it
/// as a line of `CREATE TABLE`, and `Postgres.verify` compares it through
/// its [shape]. Its actions are `NO ACTION` unless given.
///
/// The generated code lists it in `TableSchema.foreignKeys`:
///
/// ```dart
/// const key = CompositeForeignKey(
///   columns: ['customer_id', 'article_id'],
///   table: 'favorites',
///   targets: ['customer_id', 'article_id'],
///   onDelete: OnChange.cascade,
/// );
///
/// key.shape; // 'customer_id,article_id>favorites.customer_id,article_id'
/// ```
@immutable
final class CompositeForeignKey {
  /// The key of [columns] to [targets] of [table], paired by position.
  const CompositeForeignKey({
    required this.columns,
    required this.table,
    required this.targets,
    this.onDelete = OnChange.noAction,
    this.onUpdate = OnChange.noAction,
  });

  /// The columns of this table that hold the key, in its order.
  final List<String> columns;

  /// The table pointed at, by its name in Postgres.
  final String table;

  /// The columns of the key of [table], in order, as many as [columns].
  final List<String> targets;

  /// What a delete of the row pointed at does to this one.
  final OnChange onDelete;

  /// What a change of the key pointed at does to this one.
  final OnChange onUpdate;

  /// The shape the schema check compares, `a,b>table.x,y`, which leaves
  /// the actions out.
  String get shape => '${columns.join(',')}>$table.${targets.join(',')}';

  /// The constraint as a line of `CREATE TABLE`, with each action other
  /// than `NO ACTION`.
  String get sql {
    String list(List<String> names) =>
        names.map(SqlIdentifier.quote).join(', ');
    final target =
        'FOREIGN KEY (${list(columns)}) REFERENCES ${SqlIdentifier.quote(table)} '
        '(${list(targets)})';
    return '$target${onDelete.clause('DELETE')}${onUpdate.clause('UPDATE')}';
  }
}
