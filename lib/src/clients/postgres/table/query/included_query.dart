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

/// A query that reads, with each of its rows, what its relations load: an
/// entry [E], `(row, loaded)` up to `(row, first, second, third)`.
///
/// Once a query includes relations, its rows are no longer models but
/// records, and the steps that would change that shape, a write, a count,
/// a group, have no meaning on them. A type of its own keeps only the read.
///
/// `include` on any step of a query gives one, `and` extends it
/// ([IncludedQueryAnd], [IncludedQueryAndMore]) up to three relations, and
/// [get] reads it. The condition, order, limit and lock of the query apply
/// to its rows; each relation keeps its own `where`.
///
/// The caller includes a relation, adds its siblings, reads, and
/// destructures each record.
///
/// ```dart
/// final rows = await orderTable
///     .where((o) => o.status.eq('paid'))
///     .include((o) => o.orderLines)
///     .and((o) => o.notes)
///     .get();
/// final (order, lines, notes) = rows.first; // Order, List<OrderLine>, List<Note>
/// ```
final class IncludedQuery<T extends JsonModel, W extends Where<W>, E> {
  /// The rows of [_query], turned into entries by [_shape].
  IncludedQuery._(this._query, this._shape);

  /// The query whose rows are read.
  final QueryBase<T, W, dynamic, dynamic> _query;

  /// How each row becomes an entry with what its relations load.
  final _Shape<T, E> _shape;

  /// Each row of the query with what its relations load, in the order of
  /// the query.
  ///
  /// Each relation is read in one more query per level, under the owner
  /// filter of its table, or none when the query reads unscoped. Each
  /// reads at most `maxRows` rows, and more throw an [UnsafeQueryError].
  ///
  /// The queries of every level share one transaction when that saves
  /// round trips (`QueryBase._together`).
  Future<List<E>> get() => _query._together(_read);

  /// The entries [get] answers, read where the zone says.
  Future<List<E>> _read() async {
    final rows = [
      for (final row in await _query._rows())
        row.toColumnMap()['row']! as Map<String, Object?>,
    ];
    if (rows.isEmpty) return const [];
    final session = _query._session;
    return _shape.build(session.table, rows, session.system);
  }
}

/// The second relation a query includes in each row.
///
/// A second `include` would replace the first, so `and` adds a sibling
/// read with the same rows.
///
/// It is available once a query includes one relation. Its entries become
/// `(row, first, second)`, and [IncludedQueryAndMore] adds a third.
///
/// `and` follows `include` in the chain.
///
/// ```dart
/// final rows = await orderTable.all
///     .include((o) => o.orderLines)
///     .and((o) => o.owner)
///     .get();
/// final (order, lines, customer) = rows.first; // Order, List<OrderLine>, Customer?
/// ```
extension IncludedQueryAnd<T extends JsonModel, W extends Where<W>, X>
    on IncludedQuery<T, W, (T, X)> {
  /// This query, each row read with what [link] loads for it as well:
  /// `(row, first, second)`.
  IncludedQuery<T, W, (T, X, Y)> and<Y>(
    RelationLink<W, T, Y> Function(W o) link,
  ) => IncludedQuery._(
    _query,
    _shape.withSecond(link(_query._session.table.columns())),
  );
}

/// The third relation a query includes in each row.
///
/// A row may need a third relation read with it. The entries stay
/// positional records, which the generic code composes at any depth
/// without a record type generated per combination of relations.
///
/// It is available once a query includes two relations. Its entries become
/// `(row, first, second, third)`, and there is no fourth.
///
/// A second `and` follows the first in the chain.
///
/// ```dart
/// final rows = await orderTable.all
///     .include((o) => o.orderLines)
///     .and((o) => o.notes)
///     .and((o) => o.orderLines.count)
///     .get();
/// final (order, lines, notes, lineCount) = rows.first;
/// ```
extension IncludedQueryAndMore<T extends JsonModel, W extends Where<W>, X, Y>
    on IncludedQuery<T, W, (T, X, Y)> {
  /// This query, each row read with what [link] loads for it as well:
  /// `(row, first, second, third)`.
  IncludedQuery<T, W, (T, X, Y, Z)> and<Z>(
    RelationLink<W, T, Z> Function(W o) link,
  ) => IncludedQuery._(
    _query,
    _shape.withThird(link(_query._session.table.columns())),
  );
}
