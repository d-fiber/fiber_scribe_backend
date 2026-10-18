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

/// The page of a query that has an order.
///
/// Mixed only into [SortedQuery] and [FilteredSortedQuery], so that a page
/// of rows in no promised order does not compile.
base mixin _Pages<
  T extends JsonModel,
  W extends Where<W>,
  U extends Updates<U>,
  Q extends QueryBase<T, W, U, Q>
>
    on QueryBase<T, W, U, Q> {
  /// This query, keeping of the rows that hold the same value in the column
  /// [column] names only the first in its order.
  ///
  /// ```dart
  /// final latest = await orderTable.all
  ///     .order((o) => o.ownerId)
  ///     .order((o) => o.createdAt, descending: true)
  ///     .distinctOn((o) => o.ownerId)
  ///     .get();   // the last order of each owner
  /// ```
  ///
  /// The columns of `distinctOn`, one per call, open the order of the
  /// query, in the same order; another order throws a [StateError] when
  /// the query runs. A count, a sum or a cursor page of it throws too.
  Q distinctOn(Field<W, Object?> Function(W o) column) => _next(
    _state.copyWith(
      distinctOn: [
        ..._state.distinctOn,
        column(_session.table.columns()).name,
      ],
    ),
  );

  /// The page [request] asks for, read one row longer to know if more
  /// follow.
  ///
  /// ```dart
  /// final page = await orderTable.all
  ///     .order((o) => o.createdAt, descending: true)
  ///     .page(context.pageRequest());
  /// ```
  ///
  /// A page by offset walks every row it skips; `pageAfter` costs the same
  /// at the thousandth page as at the first.
  Future<Page<T>> page(PageRequest request) async {
    final rows = await _readRows(
      _select(limit: request.limit, offset: request.offset),
    );
    return Page.of([for (final row in rows) _session.read(row)], request);
  }

  /// The page [request] asks for by cursor: the rows that come after the
  /// row of its cursor in the order of this query, and the cursor of the
  /// last one when more follow.
  ///
  /// ```dart
  /// final page = await orderTable.all
  ///     .order((o) => o.createdAt, descending: true)
  ///     .pageAfter(context.cursorRequest());
  /// return context.cursorPaged(page, (order) => order.toJson());
  /// ```
  ///
  /// The key of the table follows the order, so that two rows with the same
  /// values still have one place each. The cursor holds the values of the
  /// last row, read back as parameters, never as SQL: one forged by a
  /// caller only moves within the rows the owner filter lets it reach.
  ///
  /// Throws an [ArgumentError] when the order names a column that accepts
  /// null, which has no place in a cursor, and an `invalid` [Refusal] for a
  /// cursor this query did not give.
  Future<CursorPage<T>> pageAfter(CursorRequest request) =>
      _keysetPage(request);
}
