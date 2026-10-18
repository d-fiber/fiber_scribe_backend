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

/// Every row of a table the caller may reach: it reads, and becomes a
/// [FilteredQuery] by [where] or [entireTable], a [SortedQuery] by
/// [order].
///
/// It is the first step of every query, the one a table gives by `all`.
/// It reads but cannot write or page, so that a write names its rows and a
/// page has an order before either compiles.
///
/// It reads the rows the owner filter lets the caller reach, leaving out
/// those marked deleted. [where] and [entireTable] lead to the step that
/// writes, [order] to the step that pages.
///
/// It can be read as it is, or narrowed first.
///
/// ```dart
/// final count = await orderTable.all.count();
/// final latest = await orderTable.all
///     .order((o) => o.createdAt, descending: true)
///     .limit(10)
///     .get();
/// ```
final class Query<T extends JsonModel, W extends Where<W>, U extends Updates<U>>
    extends QueryBase<T, W, U, Query<T, W, U>> {
  /// The query of every row of `session`.
  @internal
  Query(TableSession<T, Object, W, U, Object> session)
    : super._(_QueryState(session));

  /// A query on [state], for the steps that stay at this one.
  const Query._(super.state) : super._();

  @override
  Query<T, W, U> _next(_QueryState<T, W, U> state) => Query._(state);

  /// This query, keeping only the rows that match every condition [filter]
  /// writes.
  ///
  /// ```dart
  /// orderTable.where((o) => o.status.eq('paid')..total.gt(0))
  /// ```
  ///
  /// The conditions of one call, and of each call after it, are joined by
  /// `AND`, each value sent as a parameter. Throws an [ArgumentError] when
  /// [filter] writes no condition: an empty `where` would read as a bound
  /// on a write that touches every row.
  FilteredQuery<T, W, U> where(Filter<W> filter) =>
      FilteredQuery._(_state.copyWith(condition: _filtered(filter)));

  /// This query, sorted by the column [column] names.
  ///
  /// Ascending unless [descending]; its null values where Postgres puts
  /// them, or where [nulls] says. A second `order` sorts the rows that the
  /// first leaves equal.
  SortedQuery<T, W, U> order(
    Field<W, Object?> Function(W o) column, {
    bool descending = false,
    Nulls? nulls,
  }) => SortedQuery._(_ordering(column, descending, nulls));

  /// This query, allowed to update or delete every row it reaches.
  ///
  /// It is the only way to write on a table without a condition, so that a
  /// write over every row is said, never left out by mistake. The owner
  /// filter still holds: a scoped caller writes every row of its own.
  ///
  /// ```dart
  /// await noteTable.all.entireTable().delete();
  /// ```
  FilteredQuery<T, W, U> entireTable() => FilteredQuery._(_state);

  /// This query, keeping only the rows whose key columns hold one of
  /// [keys], each the values of the key in its order.
  ///
  /// A key of one column is written `IN`, a composite key as one `AND` per
  /// key joined by `OR`; the code `deleteEach` calls.
  @internal
  FilteredQuery<T, W, U> whereKeys(List<List<Object?>> keys) {
    final columns = _session.table.keys;
    final condition = columns.length == 1
        ? Membership(columns.single, [for (final key in keys) key.single])
        : Disjunction([
            for (final key in keys) Conjunction(_keyConditions(key)),
          ]);
    return FilteredQuery._(_state.copyWith(condition: condition));
  }

  /// This query, keeping only the row whose key columns hold [values], in
  /// the order of the key.
  @internal
  FilteredQuery<T, W, U> whereKey(List<Object?> values) => FilteredQuery._(
    _state.copyWith(condition: Conjunction(_keyConditions(values))),
  );

  /// This query, keeping only the row whose key columns hold [values] and
  /// whose version [column] still holds [version].
  ///
  /// The write of an optimistic lock: a row another request changed since
  /// it was read has another version, so the write finds no row instead of
  /// overwriting that change.
  @internal
  FilteredQuery<T, W, U> whereKeyAndVersion(
    List<Object?> values,
    String column,
    int version,
  ) => FilteredQuery._(
    _state.copyWith(
      condition: Conjunction([
        ..._keyConditions(values),
        Comparison(column, ComparisonOperator.equal, version),
      ]),
    ),
  );

  /// One equality per key column, with the value at the same place of
  /// [values].
  List<Condition> _keyConditions(List<Object?> values) => [
    for (final (index, column) in _session.table.keys.indexed)
      Comparison(column, ComparisonOperator.equal, values[index]),
  ];

  /// The JSON of the rows whose [column] holds one of [values], as
  /// Postgres writes them, at most [QueryBase.maxRows].
  ///
  /// Throws an [UnsafeQueryError] when more match.
  @internal
  Future<List<Map<String, Object?>>> rowsWhereIn(
    String column,
    List<Object?> values, {
    Condition? also,
  }) async {
    final among = Membership(column, values);
    final query = FilteredQuery<T, W, U>._(
      _state.copyWith(condition: also == null ? among : among & also),
    );
    return [
      for (final row in await query._rows())
        row.toColumnMap()['row']! as Map<String, Object?>,
    ];
  }

  /// How many rows of this query hold each of [values] in [column], also
  /// meeting [also], by value; a value no row holds is left out.
  ///
  /// One `count(*)` grouped by [column], which [RelatedCount] reads for
  /// every row of a query at once.
  @internal
  Future<Map<Object?, int>> countsWhereIn(
    String column,
    List<Object?> values, {
    Condition? also,
  }) async {
    final among = Membership(column, values);
    final query = FilteredQuery<T, W, U>._(
      _state.copyWith(condition: also == null ? among : among & also),
    );
    final name = SqlIdentifier.quote(column);
    final rows = await _readRows(
      query._aggregate(
        'to_jsonb(${TableSession.alias}.$name), count(*)::int',
        close: ' GROUP BY ${TableSession.alias}.$name',
      ),
    );
    return {for (final row in rows) row[0]: row[1]! as int};
  }
}

/// The rows of a table that match a condition: it reads, updates and
/// deletes, and becomes a [FilteredSortedQuery] by [order].
///
/// A write without a condition touches every row of the caller, and the
/// slip costs a table. Only this step and [FilteredSortedQuery] carry
/// `update` and `delete`, so a write names its rows or says
/// `entireTable()`.
///
/// It holds the rows the owner filter lets the caller reach that meet
/// every condition given. It writes only the rows the caller may write,
/// and a caller who may write no row of the table at all receives a
/// `denied` refusal rather than a count of zero.
///
/// Once the rows are narrowed, the same query reads them or writes them.
///
/// ```dart
/// final paid = orderTable.where((o) => o.status.eq('paid'));
/// final count = await paid.count();
/// final shipped = await paid.update((o) => o.status('shipped'));
/// final removed = await orderTable.where((o) => o.id.eq(id)).delete();
/// ```
final class FilteredQuery<
  T extends JsonModel,
  W extends Where<W>,
  U extends Updates<U>
>
    extends QueryBase<T, W, U, FilteredQuery<T, W, U>>
    with _Writes<T, W, U, FilteredQuery<T, W, U>> {
  /// A query on [state], once a condition is given or the whole table
  /// said.
  const FilteredQuery._(super.state) : super._();

  @override
  FilteredQuery<T, W, U> _next(_QueryState<T, W, U> state) =>
      FilteredQuery._(state);

  /// This query, keeping only the rows that also match every condition
  /// [filter] writes.
  ///
  /// The new conditions join those of this query by `AND`. Throws an
  /// [ArgumentError] when [filter] writes no condition.
  FilteredQuery<T, W, U> where(Filter<W> filter) =>
      _next(_state.copyWith(condition: _filtered(filter)));

  /// This query, sorted by the column [column] names.
  ///
  /// Ascending unless [descending]; its null values where Postgres puts
  /// them, or where [nulls] says.
  FilteredSortedQuery<T, W, U> order(
    Field<W, Object?> Function(W o) column, {
    bool descending = false,
    Nulls? nulls,
  }) => FilteredSortedQuery._(
    _ordering(column, descending, nulls),
  );
}

/// Every row of a table in an order: it reads and pages, and becomes a
/// [FilteredSortedQuery] by [where].
///
/// Postgres returns rows in no promised order, so two pages read without
/// one can repeat a row and skip another. Only this step and
/// [FilteredSortedQuery] carry `page`, `pageAfter` and `distinctOn`, so a
/// page has an order before it compiles.
///
/// It holds the rows the caller reaches, sorted by each column given in
/// turn. It cannot write: a write needs a condition, and the order of the
/// rows does not change what an `UPDATE` touches.
///
/// Once the rows are sorted, a page of them can be read.
///
/// ```dart
/// final page = await orderTable.all
///     .order((o) => o.createdAt, descending: true)
///     .page(context.pageRequest());
/// ```
final class SortedQuery<
  T extends JsonModel,
  W extends Where<W>,
  U extends Updates<U>
>
    extends QueryBase<T, W, U, SortedQuery<T, W, U>>
    with _Pages<T, W, U, SortedQuery<T, W, U>> {
  /// A query on [state], once an order is given.
  const SortedQuery._(super.state) : super._();

  @override
  SortedQuery<T, W, U> _next(_QueryState<T, W, U> state) =>
      SortedQuery._(state);

  /// This query, keeping only the rows that match every condition [filter]
  /// writes.
  ///
  /// Throws an [ArgumentError] when [filter] writes no condition.
  FilteredSortedQuery<T, W, U> where(Filter<W> filter) =>
      FilteredSortedQuery._(_state.copyWith(condition: _filtered(filter)));

  /// This query, sorted by the column [column] names after the orders given
  /// before.
  ///
  /// The column only decides between rows the earlier orders leave equal.
  SortedQuery<T, W, U> order(
    Field<W, Object?> Function(W o) column, {
    bool descending = false,
    Nulls? nulls,
  }) => _next(_ordering(column, descending, nulls));
}

/// The rows of a table that match a condition, in an order: it reads,
/// pages, updates and deletes.
///
/// It is the step where a condition and an order meet, which a page of
/// the rows of one status or one customer needs. It carries both the pages
/// of [SortedQuery] and the writes of [FilteredQuery].
///
/// It holds the rows the caller reaches that meet every condition, sorted
/// by each column given in turn. The order shapes the reads and the pages;
/// a write touches every row that matches, whatever the order or the
/// limit.
///
/// It is reached by narrowing and sorting, the two calls in either order.
///
/// ```dart
/// final page = await orderTable
///     .where((o) => o.status.eq('paid'))
///     .order((o) => o.createdAt, descending: true)
///     .pageAfter(context.cursorRequest());
/// ```
final class FilteredSortedQuery<
  T extends JsonModel,
  W extends Where<W>,
  U extends Updates<U>
>
    extends QueryBase<T, W, U, FilteredSortedQuery<T, W, U>>
    with
        _Pages<T, W, U, FilteredSortedQuery<T, W, U>>,
        _Writes<T, W, U, FilteredSortedQuery<T, W, U>> {
  /// A query on [state], once a condition and an order are both given.
  const FilteredSortedQuery._(super.state) : super._();

  @override
  FilteredSortedQuery<T, W, U> _next(_QueryState<T, W, U> state) =>
      FilteredSortedQuery._(state);

  /// This query, keeping only the rows that also match every condition
  /// [filter] writes.
  ///
  /// Throws an [ArgumentError] when [filter] writes no condition.
  FilteredSortedQuery<T, W, U> where(Filter<W> filter) =>
      _next(_state.copyWith(condition: _filtered(filter)));

  /// This query, sorted by the column [column] names after the orders given
  /// before.
  ///
  /// The column only decides between rows the earlier orders leave equal.
  FilteredSortedQuery<T, W, U> order(
    Field<W, Object?> Function(W o) column, {
    bool descending = false,
    Nulls? nulls,
  }) => _next(_ordering(column, descending, nulls));
}
