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

/// What a relation loads for each row of a table of [P], whose typed
/// columns are [PW]: a [HasMany] list or a [BelongsTo] row.
///
/// Reading an order with its lines and their products row by row is a
/// query per row, and a join is where a filter applied to the main table
/// forgets the joined one.
///
/// The generator of `scribe_cli` generates a relation from each `Ref`, as a getter on the
/// typed columns, and `include` and `and` read it. Each relation is one
/// more query per level, under the owner filter and the row-level security
/// of its own table, never a join; the entries are positional records, at
/// any depth.
///
/// The caller names the relation from the typed columns, can nest another
/// inside it, and adds a sibling with `and`.
///
/// ```dart
/// final rows = await orderTable.all
///     .include((o) => o.orderLines
///         .where((l) => l.quantity.gt(1))
///         .include((l) => l.product))
///     .and((o) => o.notes)
///     .get();
/// final (order, lines, notes) = rows.first;
/// ```
sealed class RelationLink<PW extends Where<PW>, P extends JsonModel, X> {
  /// A relation, built by [HasMany.of] or [BelongsTo.of].
  const RelationLink();

  /// What this relation loads for each of [rows], the JSON of rows of [P]
  /// in their order, read past the owner filter with [system] when given.
  Future<List<X>> _loadFor(List<Map<String, Object?>> rows, System? system);
}

/// A relation between the rows of [P] and the rows of a table of [C] that
/// hold the same value in a column of each: a [HasMany] or a [BelongsTo].
///
/// Both read the related rows the same way: the values of [_local] in the
/// rows of [P], then the rows of [_table] whose [_remote] holds one of them,
/// in one query under the owner filter of [_table], each turned into an
/// entry [E] by [_shape]. They differ only in how the entries are handed
/// back to each row, a list or a single row, which [_assemble] says.
sealed class _TableLink<
  PW extends Where<PW>,
  P extends JsonModel,
  C extends JsonModel,
  CW extends Where<CW>,
  E,
  X
>
    extends RelationLink<PW, P, X> {
  /// The relation of the rows of [P] by [_local] to the rows of [_table] by
  /// [_remote], turned into entries by [_shape] and kept by [_condition].
  const _TableLink(
    this._table,
    this._local,
    this._remote,
    this._shape,
    this._condition,
    this._parent,
  );

  /// The table of the related rows.
  final TableClient<C, dynamic, CW, dynamic, dynamic> _table;

  /// The column of [P] whose values name the related rows: the key of a
  /// row of [P] for a [HasMany], its reference for a [BelongsTo].
  final String _local;

  /// The column of [_table] that holds the values of [_local]: the
  /// reference for a [HasMany], the key for a [BelongsTo].
  final String _remote;

  /// How the rows read become entries.
  final _Shape<C, E> _shape;

  /// The condition the related rows also meet, or null for every row.
  final Condition? _condition;

  /// The typed columns this relation was named from, which a condition on
  /// the related rows is added to; null for a relation built elsewhere.
  final PW? _parent;

  /// What each of [rows] receives from [found], the related rows read, and
  /// [entries], the entry of each of them in the same order.
  List<X> _assemble(
    List<Map<String, Object?>> rows,
    List<Map<String, Object?>> found,
    List<E> entries,
  );

  @override
  Future<List<X>> _loadFor(
    List<Map<String, Object?>> rows,
    System? system,
  ) async {
    final found = await _rowsFor(rows, system);
    return _assemble(rows, found, await _shape.build(_table, found, system));
  }

  /// The JSON of the rows of [_table] related to one of [rows], read with
  /// [system] when given, under [_condition]; none when no row of [rows]
  /// names one.
  Future<List<Map<String, Object?>>> _rowsFor(
    List<Map<String, Object?>> rows,
    System? system,
  ) async {
    final values = _valuesIn(rows, _local);
    if (values.isEmpty) return const [];
    return _table.rowsWhereIn(
      _remote,
      values,
      system: system,
      condition: _condition,
    );
  }

  /// [_parent] with the condition that a related row meeting [conditions]
  /// and [_condition] exists, or does not when [exists] is false.
  ///
  /// Throws a [StateError] whose message is [outsideWhere] when this
  /// relation was not named from a `where`.
  PW _withRelated(
    List<Condition> conditions, {
    required String outsideWhere,
    bool exists = true,
  }) {
    final parent = _parent ?? (throw StateError(outsideWhere));
    return parent.addCondition(
      RelatedRows(
        table: _table,
        column: _local,
        target: _remote,
        conditions: [?_condition, ...conditions],
        exists: exists,
      ),
    );
  }

  /// [_condition] with every condition [filter] writes on the typed columns
  /// of [_table], for a `where` on this relation.
  ///
  /// Throws an [ArgumentError] when [filter] writes no condition.
  Condition _narrowed(Filter<CW> filter) =>
      _and(_condition, filter(_table.columns()).conditions);
}

/// The rows of a table of [C] that reference a row of [P], each turned
/// into an entry [E]: the row itself, or the row with what it includes.
///
/// The lines of an order, the notes of an order, are read with it on
/// nearly every screen that shows it. Read row by row, they cost a query
/// per order; joined, they repeat the order on every line and escape the
/// owner filter of their own table.
///
/// The generator of `scribe_cli` generates it on the typed columns of [P], named by the
/// model of [C] in the plural, `orderLines` for each `Ref(orders)` of
/// `OrderLine`. Read by `include`, it is one query for all the rows of the
/// query, `order_id = ANY(...)`, under the owner filter of [C], at most
/// `maxRows` rows; each row receives a list, empty when nothing references
/// it. Inside a `where`, [some] and [none] filter the rows of [P] by their
/// related rows instead; [count] reads how many there are.
///
/// It can be included as it is, narrowed by its own `where`, nested with
/// an `include` of its own, or used inside a `where` to filter the rows.
///
/// ```dart
/// final rows = await orderTable.all
///     .include((o) => o.orderLines.where((l) => l.quantity.gt(5)))
///     .get();
/// final (order, lines) = rows.first; // Order, List<OrderLine>
///
/// final withLines = await orderTable
///     .where((o) => o.orderLines.some())
///     .get();
/// ```
final class HasMany<
  PW extends Where<PW>,
  P extends JsonModel,
  C extends JsonModel,
  CW extends Where<CW>,
  E
>
    extends _TableLink<PW, P, C, CW, E, List<E>> {
  /// The rows of [table] whose [column] holds the key [parentKey] of a row
  /// of [P], turned into entries by [shape] and kept by [condition].
  const HasMany._(
    TableClient<C, dynamic, CW, dynamic, dynamic> table,
    String column,
    String parentKey,
    _Shape<C, E> shape,
    Condition? condition, [
    PW? parent,
  ]) : super(table, parentKey, column, shape, condition, parent);

  /// The rows of [table] whose [column] holds the key [parentKey] of a row
  /// of [P], for the code the generator of `scribe_cli` writes.
  static HasMany<PW, P, C, CW, C> of<
    PW extends Where<PW>,
    P extends JsonModel,
    C extends JsonModel,
    CW extends Where<CW>
  >(
    TableClient<C, dynamic, CW, dynamic, dynamic> table,
    String column,
    String parentKey, [
    PW? parent,
  ]) => HasMany._(table, column, parentKey, _Rows<C>(), null, parent);

  /// The rows of the query that have at least one related row meeting
  /// every condition [filter] writes, or any related row without it.
  ///
  /// ```dart
  /// orderTable.where((o) => o.orderLines.some((l) => l.quantity.gt(5)))
  /// ```
  ///
  /// The related rows are filtered as the query is, under the owner filter
  /// of the caller or past it with the same proof. Throws a [StateError]
  /// when this relation was not named from a `where`.
  PW some([Filter<CW>? filter]) => _related(filter, exists: true);

  /// The rows of the query that have no related row meeting every
  /// condition [filter] writes, or no related row at all without it.
  ///
  /// ```dart
  /// orderTable.where((o) => o.notes.none())
  /// ```
  ///
  /// Throws a [StateError] when this relation was not named from a `where`.
  PW none([Filter<CW>? filter]) => _related(filter, exists: false);

  /// How many related rows each row has, read with it by `include`.
  ///
  /// ```dart
  /// orderTable.all.include((o) => o.orderLines.count)
  /// ```
  ///
  /// A `where` on this relation before `count` counts only the rows that
  /// meet it.
  RelatedCount<PW, P, C> get count => RelatedCount._(this);

  /// Adds to the typed columns of the `where` the condition on the related
  /// rows that [filter] writes, which exist, or do not when not [exists].
  ///
  /// Throws a [StateError] when this relation was not named from a `where`.
  PW _related(Filter<CW>? filter, {required bool exists}) => _withRelated(
    [if (filter != null) ...filter(_table.columns()).conditions],
    outsideWhere: 'some and none are written inside a where.',
    exists: exists,
  );

  /// This relation, keeping only the rows that also match every condition
  /// [filter] writes on their typed columns.
  ///
  /// Throws an [ArgumentError] when [filter] writes no condition.
  HasMany<PW, P, C, CW, E> where(Filter<CW> filter) =>
      HasMany._(_table, _remote, _local, _shape, _narrowed(filter), _parent);

  /// This relation, its rows turned into entries by [shape].
  HasMany<PW, P, C, CW, E2> _shaped<E2>(_Shape<C, E2> shape) =>
      HasMany._(_table, _remote, _local, shape, _condition, _parent);

  /// Each row receives the entries of the rows that reference it, in the
  /// order they were read, or an empty list.
  @override
  List<List<E>> _assemble(
    List<Map<String, Object?>> rows,
    List<Map<String, Object?>> found,
    List<E> entries,
  ) {
    final byParent = <Object?, List<E>>{};
    for (final (index, child) in found.indexed) {
      (byParent[child[_remote]] ??= []).add(entries[index]);
    }
    return [for (final row in rows) byParent[row[_local]] ?? <E>[]];
  }
}

/// The row of a table of [C] that a row of [P] references, turned into an
/// entry [E], or null when there is none the caller may read: a key left
/// null, a row of another owner, a row marked deleted.
///
/// A line shown with its order, a member with its team, needs the row its
/// key names. Read row by row, it is a query per row; joined, the row
/// referenced escapes the owner filter of its own table.
///
/// The generator of `scribe_cli` generates it on the typed columns of [P], named by the
/// field without its `Id`, `order` for the `orderId` of `OrderLine`.
/// Read by `include`, it is one query for all the rows of the query, under
/// the owner filter of [C]. The entry is always nullable, even when the key
/// is not: the owner filter, the row-level security or a soft delete can
/// hide the row, and the type says so rather than throw on the read.
/// Inside a `where`, [matches] filters the rows of [P] by the row they
/// reference instead.
///
/// It is either included, or used inside a `where` to filter the rows.
///
/// ```dart
/// final rows = await orderLineTable.all.include((l) => l.order).get();
/// final (line, order) = rows.first; // OrderLine, Order?
///
/// final paidLines = await orderLineTable
///     .where((l) => l.order.matches((o) => o.status.eq('paid')))
///     .get();
/// ```
final class BelongsTo<
  PW extends Where<PW>,
  P extends JsonModel,
  C extends JsonModel,
  CW extends Where<CW>,
  E
>
    extends _TableLink<PW, P, C, CW, E, E?> {
  /// The relation of a row of [P] to the row of [_table] whose key
  /// [_remote] its column [_local] holds, turned into an entry by [_shape]
  /// and kept by [_condition].
  const BelongsTo._(
    super._table,
    super._local,
    super._remote,
    super._shape,
    super._condition, [
    super._parent,
  ]);

  /// The row of [table] whose key [key] the column [reference] of a row of
  /// [P] holds, for the code the generator of `scribe_cli` writes.
  static BelongsTo<PW, P, C, CW, C> of<
    PW extends Where<PW>,
    P extends JsonModel,
    C extends JsonModel,
    CW extends Where<CW>
  >(
    TableClient<C, dynamic, CW, dynamic, dynamic> table,
    String reference,
    String key, [
    PW? parent,
  ]) => BelongsTo._(table, reference, key, _Rows<C>(), null, parent);

  /// The rows of the query whose referenced row meets every condition
  /// [filter] writes.
  ///
  /// ```dart
  /// orderLineTable.where((l) => l.order.matches((o) => o.status.eq('paid')))
  /// ```
  ///
  /// Throws a [StateError] when this relation was not named from a `where`.
  PW matches(Filter<CW> filter) => _withRelated(
    filter(_table.columns()).conditions,
    outsideWhere: 'matches is written inside a where.',
  );

  /// This relation, keeping the row only when it also matches every
  /// condition [filter] writes on its typed columns.
  ///
  /// Throws an [ArgumentError] when [filter] writes no condition.
  BelongsTo<PW, P, C, CW, E> where(Filter<CW> filter) =>
      BelongsTo._(_table, _local, _remote, _shape, _narrowed(filter), _parent);

  /// This relation, its row turned into an entry by [shape].
  BelongsTo<PW, P, C, CW, E2> _shaped<E2>(_Shape<C, E2> shape) =>
      BelongsTo._(_table, _local, _remote, shape, _condition, _parent);

  /// Each row receives the entry of the row its reference names, or null
  /// when that row was not read.
  @override
  List<E?> _assemble(
    List<Map<String, Object?>> rows,
    List<Map<String, Object?>> found,
    List<E> entries,
  ) {
    final byKey = {
      for (final (index, row) in found.indexed) row[_remote]: entries[index],
    };
    return [for (final row in rows) byKey[row[_local]]];
  }
}

/// The distinct values that are not null of [column] in [rows], the keys
/// a relation reads its related rows by.
List<Object> _valuesIn(List<Map<String, Object?>> rows, String column) => [
  ...{
    for (final row in rows)
      if (row[column] case final value?) value,
  },
];
