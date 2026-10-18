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

part of 'query.dart';

/// How many rows of a table of [C] reference each row of [P]: the count of
/// a [HasMany], read with each row by `include`.
///
/// A list of orders that shows how many lines each has does not need the
/// lines. Including them to take their length reads every line, up to
/// `maxRows` per level, and a `count()` per order is a query per row.
///
/// `count` on a [HasMany] gives one, after its `where` if any. It is one
/// more query for all the rows of the query, a `count(*)` grouped by the
/// reference, under the owner filter of the related table; a row that
/// nothing references counts zero.
///
/// It is included like any relation, as many as three side by side.
///
/// ```dart
/// final rows = await orderTable.all
///     .include((o) => o.orderLines.count)
///     .and((o) => o.orderLines.where((l) => l.quantity.gt(5)).count)
///     .get();
/// final (order, lines, large) = rows.first; // Order, int, int
/// ```
final class RelatedCount<
  PW extends Where<PW>,
  P extends JsonModel,
  C extends JsonModel
>
    extends RelationLink<PW, P, int> {
  /// The count of the rows [_rows] reads.
  const RelatedCount._(this._rows);

  /// The related rows counted.
  final HasMany<PW, P, C, dynamic, dynamic> _rows;

  @override
  Future<List<int>> _loadFor(
    List<Map<String, Object?>> rows,
    System? system,
  ) async {
    final keys = _valuesIn(rows, _rows._local);
    if (keys.isEmpty) return [for (final _ in rows) 0];
    final counts = await _rows._table.countsWhereIn(
      _rows._remote,
      keys,
      system: system,
      condition: _rows._condition,
    );
    return [for (final row in rows) counts[row[_rows._local]] ?? 0];
  }
}
