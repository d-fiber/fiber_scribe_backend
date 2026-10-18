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

/// A column of a row read by `Postgres.unscopedSql`, and the type of its
/// value.
///
/// A row read by raw SQL is a map of names to untyped values, and a name
/// mistyped at a read site, or a cast repeated at each one, fails only when
/// that line runs. Declared once as a constant, the column carries its name
/// and its type together, and `Row.get` answers a `T`.
///
/// A column holds a name and a type, nothing more, and two columns are equal
/// when their names are, whatever their type. Nothing checks the type against the
/// database until `Row.get` casts the value.
///
/// A table query does not use it: its rows are read by the table's `read`,
/// and its conditions name their columns with `Field`.
///
/// Declare it next to the SQL that selects it, then read each row with it:
///
/// ```dart
/// const count = Column<int>('n');
///
/// final rows = await Postgres.unscopedSql(
///   system,
///   r'SELECT status, count(*)::int AS n FROM orders WHERE owner_id = $1 GROUP BY status',
///   [accountId],
/// );
/// rows.first.get(count); // 3
/// ```
@immutable
final class Column<T> {
  /// The column named [name] in the result.
  const Column(this.name);

  /// The name of the column in the result.
  final String name;

  @override
  bool operator ==(Object other) => other is Column && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'Column($name)';
}
