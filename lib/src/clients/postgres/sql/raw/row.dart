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

import 'package:scribe/src/clients/postgres/sql/raw/column.dart';

/// A row answered by `Postgres.unscopedSql`, read back column by column.
///
/// The driver answers a row as a map of names to untyped values. Read
/// through a [Column], a value comes out with the type the column declares,
/// and a column the statement did not select fails with its name instead of
/// reading as null.
///
/// A row holds the values of one result row, by the name each takes in the
/// result, as the driver decoded them: an `int` for an `int4`, a `String` for
/// a `text`, a [DateTime] for a `timestamptz`. A table query never answers
/// one, since its rows are models.
///
/// Each value is read through the column declared for it:
///
/// ```dart
/// const status = Column<String>('status');
/// const count = Column<int>('n');
///
/// final rows = await Postgres.unscopedSql(
///   system,
///   'SELECT status, count(*)::int AS n FROM orders GROUP BY status',
/// );
/// final byStatus = {for (final row in rows) row.get(status): row.get(count)};
/// ```
final class Row {
  /// A row holding [_values] by column name.
  Row(this._values);

  /// The values of this row, by the name of their column in the result.
  final Map<String, Object?> _values;

  /// The value of [column] in this row.
  ///
  /// Throws a [StateError] when the column was not read, and a [TypeError]
  /// when its value is not a `T`: the declaration of the column does not
  /// match the table.
  T get<T>(Column<T> column) {
    if (!_values.containsKey(column.name)) {
      throw StateError('The column ${column.name} was not read.');
    }
    return _values[column.name] as T;
  }
}
