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

part of '../table_session.dart';

/// The writes of a [TableSession] on rows named by their keys: a delete of
/// several keys, and an update that sets other values on each row.
///
/// Each one takes at most [TableSession.maxBatch] rows and runs as one
/// statement, so the rows change together; the owner filter keeps the rows
/// of others out, and a key that names no row it lets through is passed
/// over rather than refused.
base mixin _KeyedWrites<
  T extends JsonModel,
  K extends Object,
  W extends Where<W>,
  U extends Updates<U>,
  D extends Object
>
    on _TableAccess<T, K, W, U, D> {
  /// Deletes the rows whose keys are [keys], and answers how many it
  /// deleted; a key that names no row the caller may write is passed over.
  ///
  /// On a table with a `deletedAt` column, the rows are marked deleted.
  ///
  /// Throws an [ArgumentError] past [TableSession.maxBatch] keys.
  Future<WriteResult<int>> deleteEach(List<K> keys) async {
    if (keys.isEmpty) return const Written(0);
    _requireBatch(keys.length, 'keys');
    return all.whereKeys([
      for (final key in keys) table.keyValues(key),
    ]).delete();
  }

  /// Sets on each row of key `K` the values its function writes, every row
  /// in one statement, and answers how many rows changed.
  ///
  /// ```dart
  /// await orderTable.updateEach([
  ///   (first.id, (o) => o.status('shipped')),
  ///   (second.id, (o) => o.status('cancelled')),
  /// ]);
  /// ```
  ///
  /// Every function sets the same columns, and none adds to one: the rows
  /// travel as one list. The owner filter keeps the rows of others out, and
  /// a key that names no row it lets through is passed over.
  ///
  /// Throws an [ArgumentError] past [TableSession.maxBatch] rows, for
  /// functions that set different columns, or for one that sets none or adds
  /// to one.
  Future<WriteResult<int>> updateEach(
    List<(K, U Function(U o))> changes,
  ) async {
    if (changes.isEmpty) return const Written(0);
    refuseView();
    _requireBatch(changes.length, 'changes');
    final List<Map<String, Object?>> rows;
    try {
      rows = [for (final (key, values) in changes) _keyedUpdate(key, values)];
    } on ColumnValueError catch (error) {
      return Rejected(TableSession.refusalOf(error));
    }
    final columns = [
      for (final name in _set(rows))
        if (!table.keys.contains(name)) name,
    ];
    if (columns.isEmpty) {
      throw ArgumentError('An updateEach sets at least a column.');
    }
    final reach = this.reach(write: true);
    if (reach is MatchesNothing) return const Rejected(_notYours);
    final statement = SqlStatement()
      ..write('UPDATE ')
      ..writeIdentifier(table.name)
      ..write(' AS ${TableSession.alias} SET');
    _writeColumns(statement, columns);
    statement.write(' = (SELECT');
    _writeColumns(statement, columns, parenthesized: false, prefix: 'v.');
    statement.write(')');
    for (final stamp in _changeStamps()) {
      statement.write(', $stamp');
    }
    final matches = [
      for (final column in table.keys)
        '${TableSession.alias}.${SqlIdentifier.quote(column)} = v.${SqlIdentifier.quote(column)}',
    ].join(' AND ');
    _writeRecords(statement, TableSession.encodeJson(rows), many: true);
    statement.write(' AS v WHERE $matches');
    if (reach != null) {
      statement.write(' AND ');
      reach.writeTo(statement);
    }
    if (table.schema.deletedAt case final column?) {
      statement.write(
        ' AND ${TableSession.alias}.${SqlIdentifier.quote(column)} IS NULL',
      );
    }
    return WriteFailure.capture(
      table.name,
      () async => (await execute(statement)).affectedRows,
    );
  }

  /// The row [updateEach] sends for the row of key [key]: the values
  /// [values] sets, with the key columns that match it.
  ///
  /// Throws a [ColumnValueError] for a value its column cannot hold, and an
  /// [ArgumentError] when [values] adds to a column.
  Map<String, Object?> _keyedUpdate(K key, U Function(U o) values) {
    final updates = values(table.updates());
    if (updates.increments.isNotEmpty) {
      throw ArgumentError('An updateEach sets values, it adds to none.');
    }
    final keyValues = table.keyValues(key);
    return {
      ...updates.values,
      for (final (index, column) in table.keys.indexed)
        column: keyValues[index],
    };
  }
}
