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

/// The inserts of a [TableSession]: one row, several in one statement,
/// those whose key is free, and an import in batches.
///
/// Each one checks the values against their columns before anything is
/// sent, and claims each row for the scope of the session, so that a row
/// never lands among the rows of another owner.
base mixin _RowInserts<
  T extends JsonModel,
  K extends Object,
  W extends Where<W>,
  U extends Updates<U>,
  D extends Object
>
    on _TableAccess<T, K, W, U, D> {
  /// Writes [value] as a new row, and answers the row as stored.
  ///
  /// A caller writing into an owned table owns the row: an owner column left
  /// empty is filled with the caller, and one naming someone else is a
  /// `denied` failure.
  Future<WriteResult<T>> insert(D value) async =>
      (await insertAll([value])).map((rows) => rows.single);

  /// Writes [values] as new rows in one statement, all or none.
  ///
  /// A value its column cannot hold, a text longer than its `varchar`, is
  /// an `invalid` failure naming the field, before anything is sent.
  ///
  /// A column the generated writer leaves out is not written, so that its
  /// default applies: a null field whose column has a default, a serial,
  /// an identity or a generated column. A key present with null writes
  /// NULL. Every value must write the same columns.
  ///
  /// Throws an [ArgumentError] past [TableSession.maxBatch] values, or for
  /// values that write different columns.
  Future<WriteResult<List<T>>> insertAll(List<D> values) => _insert(values);

  /// Writes the rows of [values] whose key, or a unique value, no row holds
  /// yet, and answers those written; the others are passed over.
  ///
  /// ```dart
  /// final added = await tagTable.insertMissing(drafts);   // the new tags only
  /// ```
  ///
  /// It is `INSERT ... ON CONFLICT DO NOTHING`: a row another caller holds,
  /// past the owner filter, is passed over as well, never replaced.
  Future<WriteResult<List<T>>> insertMissing(List<D> values) => _insert(
    values,
    conflict: (statement, columns) =>
        statement.write(' ON CONFLICT DO NOTHING'),
  );

  /// Writes every row of [values], [batchSize] at a time, all or none, and
  /// answers how many it wrote.
  ///
  /// ```dart
  /// final imported = await productTable.importAll(parseCsv(file));
  /// ```
  ///
  /// For an import of more rows than [insertAll] takes: each batch is one
  /// statement whose rows travel as one JSON parameter, and every batch runs
  /// in one transaction, so a refused row writes nothing. The rows written
  /// are not read back. `COPY`, faster still, is not offered by the driver.
  ///
  /// Throws an [ArgumentError] for a [batchSize] out of 1 to
  /// [TableSession.maxBatch].
  Future<WriteResult<int>> importAll(
    Iterable<D> values, {
    int batchSize = TableSession.maxBatch,
  }) async {
    if (batchSize < 1 || batchSize > TableSession.maxBatch) {
      throw ArgumentError.value(
        batchSize,
        'batchSize',
        'must be 1 to ${TableSession.maxBatch}',
      );
    }
    try {
      return await Postgres.transaction(() async {
        var total = 0;
        final batch = <D>[];
        Future<void> flush() async {
          if (batch.isEmpty) return;
          total += _accepted(
            await _insertStatement(List.of(batch), null).then(
              (statement) => WriteFailure.capture(
                table.name,
                () async => (await execute(statement)).affectedRows,
              ),
            ),
          );
          batch.clear();
        }

        for (final value in values) {
          batch.add(value);
          if (batch.length == batchSize) await flush();
        }
        await flush();
        return Written(total);
      });
    } on _Refused catch (refused) {
      return Rejected(refused.refusal);
    }
  }

  /// Writes [values] as new rows in one statement, with [conflict] writing
  /// what a row whose key or unique value is taken does, given the columns
  /// written, and answers the rows as stored.
  Future<WriteResult<List<T>>> _insert(
    List<D> values, {
    void Function(SqlStatement statement, List<String> columns)? conflict,
  }) async {
    if (values.isEmpty) return const Written([]);
    return _insertStatement(values, conflict).then((statement) {
      statement.write(' RETURNING ${rowExpression()} AS row');
      return WriteFailure.capture(table.name, () async {
        final result = await execute(statement);
        return [for (final row in result) read(row)];
      });
    });
  }

  /// The statement that writes [values] as new rows, with [conflict]
  /// writing what a row whose key or unique value is taken does; the
  /// refusal of a value its column cannot hold, or of a row the caller may
  /// not write.
  ///
  /// Throws an [ArgumentError] past [TableSession.maxBatch] values.
  WriteResult<SqlStatement> _insertStatement(
    List<D> values,
    void Function(SqlStatement statement, List<String> columns)? conflict,
  ) {
    refuseView();
    _requireBatch(values.length, 'values');
    final rows = <Map<String, Object?>>[];
    for (final value in values) {
      switch (_claimedRow(value)) {
        case Written(value: final row):
          rows.add(row);
        case Rejected(:final refusal):
          return Rejected(refusal);
      }
    }
    final columns = _set(rows);
    final statement = SqlStatement();
    _writeInsert(statement, columns, TableSession.encodeJson(rows), many: true);
    conflict?.call(statement, columns);
    return Written(statement);
  }
}

/// The value of [result], a part of a write of several statements, or a
/// [_Refused] that rolls the whole write back when it was refused.
T _accepted<T>(WriteResult<T> result) => switch (result) {
  Written(:final value) => value,
  Rejected(:final refusal) => throw _Refused(refusal),
};
