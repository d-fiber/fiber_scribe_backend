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

/// The rows of a table of [T] reached from a row of [P] through the rows
/// of a join table of [J] that reference both: the many-to-many relation.
///
/// An article is the favorite of many customers and a customer has many
/// favorite articles; the join table holds the pairs, and reading the
/// articles of each customer row by row is a query per row.
///
/// The join rows are read under their own owner filter, then the rows they
/// name under theirs, two queries in all whatever the number of rows of
/// the query; a pair whose row cannot be read is left out, so the list
/// never holds null.
///
/// It starts from the join rows of a row and names the row each one
/// references.
///
/// ```dart
/// final rows = await customerTable.all
///     .include((o) => o.favorites.through((f) => f.article))
///     .get();
/// final (customer, articles) = rows.first; // Customer, List<Article>
/// ```
final class Through<
  PW extends Where<PW>,
  P extends JsonModel,
  J extends JsonModel,
  T
>
    extends RelationLink<PW, P, List<T>> {
  /// The rows [_target] names from each join row [_joins] reads.
  const Through._(this._joins, this._target);

  /// The join rows of each row of [P].
  final HasMany<PW, P, J, dynamic, J> _joins;

  /// The row each join row names, or null when none can be read.
  final RelationLink<dynamic, J, T?> _target;

  @override
  Future<List<List<T>>> _loadFor(
    List<Map<String, Object?>> rows,
    System? system,
  ) async {
    final joins = await _joins._rowsFor(rows, system);
    final targets = await _target._loadFor(joins, system);
    final byParent = <Object?, List<T>>{};
    for (final (index, join) in joins.indexed) {
      final list = byParent[join[_joins._remote]] ??= [];
      if (targets[index] case final target?) list.add(target);
    }
    return [for (final row in rows) byParent[row[_joins._local]] ?? <T>[]];
  }
}
