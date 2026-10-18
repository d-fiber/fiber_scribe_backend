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

part of 'condition.dart';

/// The rows that come after one row in an order: the keyset condition of a
/// page read by cursor.
///
/// For the order `a ASC, b DESC, id ASC` and the values of the row, it is
/// `a > va OR (a = va AND b < vb) OR (a = va AND b = vb AND id > vid)`.
///
/// Unlike an `OFFSET`, which reads and drops every row before the page, it
/// starts where the previous page ended, so a deep page costs as little as
/// the first. The query that builds it ends the order on the key, so that
/// no two rows tie, and refuses an order on a column that accepts null,
/// which no comparison could place.
final class Keyset extends Condition {
  /// The rows after the row whose [columns], each with whether it is
  /// descending, hold [values].
  const Keyset(this.columns, this.values);

  /// The columns of the order, each with whether it is descending.
  final List<(String, bool)> columns;

  /// The values of the row the page starts after, one per column of
  /// [columns], in the same order.
  final List<Object?> values;

  @override
  void writeTo(SqlStatement statement) {
    statement.write('(');
    for (var depth = 0; depth < columns.length; depth++) {
      if (depth > 0) statement.write(' OR ');
      statement.write('(');
      for (var index = 0; index <= depth; index++) {
        final (column, descending) = columns[index];
        if (index > 0) statement.write(' AND ');
        statement
          ..writeIdentifier(column)
          ..write(index < depth ? ' = ' : (descending ? ' < ' : ' > '))
          ..writeParameter(values[index]);
      }
      statement.write(')');
    }
    statement.write(')');
  }
}
