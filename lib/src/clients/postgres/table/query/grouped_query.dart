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

/// The rows of a query gathered into groups, one per value of the columns
/// they are made by.
///
/// A count of orders per status, a revenue per month, are one
/// statement in Postgres. Reading the rows to add them up in Dart moves
/// every row over the wire and stops at `maxRows`; `GROUP BY` returns one
/// row per group.
///
/// `groupBy` or `groupByTime` on any step of a query gives one, and a
/// second call extends it; [having] narrows it and [select] reads it.
/// The conditions and the owner filter of the query choose the rows; its
/// order, limit and offset do not apply to the groups. At most `maxRows`
/// groups are read, and a query with a `distinctOn` throws a [StateError].
///
/// The caller groups the rows, keeps the groups that matter, and reads a
/// record per group.
///
/// ```dart
/// final bigCustomers = await orderTable.all
///     .groupBy((o) => o.ownerId)
///     .having((h) => h.count().gt(5))
///     .select((g) => (owner: g.value((o) => o.ownerId), orders: g.count()));
/// ```
final class GroupedQuery<
  T extends JsonModel,
  W extends Where<W>,
  U extends Updates<U>
> {
  /// The groups of [_query] made by [_keys], kept by [_having].
  GroupedQuery._(this._query, this._keys, [this._having = const []]);

  /// The query whose rows are grouped.
  final QueryBase<T, W, U, Object?> _query;

  /// The columns the groups are made by, in order.
  final List<_GroupKey> _keys;

  /// The conditions a group meets to be read, on its aggregates.
  final List<_GroupCondition> _having;

  /// These groups, made by the column [column] names as well.
  GroupedQuery<T, W, U> groupBy(Field<W, Object?> Function(W o) column) =>
      GroupedQuery._(_query, [
        ..._keys,
        _GroupKey.of(column(_query._session.table.columns())),
      ], _having);

  /// These groups, made by the time the column [column] names cut to its
  /// [unit] as well.
  GroupedQuery<T, W, U> groupByTime(
    OrderedField<W, DateTime?> Function(W o) column,
    TimeUnit unit,
  ) => GroupedQuery._(_query, [
    ..._keys,
    _GroupKey.time(
      _query._session.table,
      column(_query._session.table.columns()),
      unit,
    ),
  ], _having);

  /// These groups, keeping only those whose aggregates meet every
  /// condition [filter] writes.
  ///
  /// ```dart
  /// orderTable.all
  ///     .groupBy((o) => o.ownerId)
  ///     .having((h) => h.count().gt(5)..sum((o) => o.totalCents).gte(10000))
  /// ```
  ///
  /// Throws an [ArgumentError] when [filter] writes no condition.
  GroupedQuery<T, W, U> having(void Function(Having<W> h) filter) {
    final having = Having<W>._(_query._session.table.columns);
    filter(having);
    if (having._conditions.isEmpty) {
      throw ArgumentError('A having holds at least one condition.');
    }
    return GroupedQuery._(_query, _keys, [..._having, ...having._conditions]);
  }

  /// The values [read] takes from each group.
  ///
  /// ```dart
  /// final byStatus = await orderTable.all
  ///     .groupBy((o) => o.status)
  ///     .select((g) => (
  ///       status: g.value((o) => o.status),
  ///       orders: g.count(),
  ///       total: g.sum((o) => o.totalCents),
  ///     ));
  /// ```
  ///
  /// [read] runs once on the first group to learn what it asks, then once
  /// per group: two statements, the first reading a single group. No group
  /// gives an empty list. At most `maxRows` groups are read; more throw an
  /// [UnsafeQueryError]. The two statements share one transaction when that
  /// saves round trips (`QueryBase._together`).
  Future<List<R>> select<R>(R Function(Selection<W> g) read) =>
      _query._together(() => _select(read));

  /// The values [select] reads, once in the transaction it chose.
  Future<List<R>> _select<R>(R Function(Selection<W> g) read) async {
    final session = _query._session;
    final first = await _query._readRows(_statement(const [], limit: 1));
    if (first.isEmpty) return const [];
    final recorder = Selection<W>._(
      session.table.columns,
      _Recording(_keysOf(first.single)),
    );
    read(recorder);
    final asked = recorder._asked;
    final rows = await _query._readRows(
      _statement(asked, limit: QueryBase.maxRows + 1),
    );
    if (rows.length > QueryBase.maxRows) {
      throw UnsafeQueryError.tooManyRows(session.table.name, QueryBase.maxRows);
    }
    return [
      for (final row in rows)
        read(
          Selection<W>._(
            session.table.columns,
            _FromAggregates(
              [for (var i = 0; i < asked.length; i++) row[_keys.length + i]],
              asked,
              _keysOf(row),
            ),
          ),
        ),
    ];
  }

  /// The JSON of the key written [sql] in each group, as text when it is a
  /// `numeric`, so that no digit is lost.
  static String _keyExpression(String sql, {required bool text}) =>
      'to_jsonb($sql${text ? '::text' : ''})';

  /// The values of the keys in [row], by label, read from its first
  /// columns in the order of the keys.
  Map<String, Object?> _keysOf(pg.ResultRow row) => {
    for (final (index, key) in _keys.indexed) key.label: row[index],
  };

  /// The statement that reads the keys and [aggregates] of at most [limit]
  /// groups, under the `WHERE` of the query and the `HAVING` of these
  /// groups.
  ///
  /// Throws a [StateError] when the query has a `distinctOn`.
  SqlStatement _statement(List<_Aggregate> aggregates, {required int limit}) {
    final text = _query._session.table.textColumns;
    final keys = [
      for (final key in _keys)
        _keyExpression(key.sql, text: text.contains(key.label)),
    ];
    if (_query._state.distinctOn.isNotEmpty) {
      throw StateError('A query with a distinctOn is not grouped.');
    }
    final statement = SqlStatement()
      ..write(
        'SELECT ${[...keys, for (final a in aggregates) a.expression].join(', ')} FROM ',
      )
      ..writeIdentifier(_query._session.table.name)
      ..write(' AS ${TableSession.alias}');
    _query._writeWhere(statement);
    statement.write(
      ' GROUP BY ${[for (final key in _keys) key.sql].join(', ')}',
    );
    for (final (index, condition) in _having.indexed) {
      statement
        ..write(index == 0 ? ' HAVING ' : ' AND ')
        ..write('${condition.expression} ${condition.comparator.sql} ')
        ..writeParameter(condition.value);
    }
    statement
      ..write(' LIMIT ')
      ..writeParameter(limit);
    return statement;
  }
}

/// The values [read] takes from the rows of [query]: one entry per row
/// when it reads values, one entry for all of them when it reads only
/// aggregates.
Future<List<R>>
_selectRows<T extends JsonModel, W extends Where<W>, U extends Updates<U>, R>(
  QueryBase<T, W, U, Object?> query,
  R Function(Selection<W> r) read,
) async {
  final session = query._session;
  final recorder = Selection<W>._(session.table.columns, const _Recording());
  try {
    read(recorder);
  } on _ReadsRows {
    return [
      for (final row in await query._rows())
        read(
          Selection<W>._(
            session.table.columns,
            _FromRow(row.toColumnMap()['row']! as Map<String, Object?>),
          ),
        ),
    ];
  }
  final asked = recorder._asked;
  if (asked.isEmpty) {
    throw StateError('A select reads at least one value or aggregate.');
  }
  final rows = await query._readRows(
    query._aggregate(asked.map((aggregate) => aggregate.expression).join(', ')),
  );
  final row = rows.single;
  return [
    read(
      Selection<W>._(
        session.table.columns,
        _FromAggregates([for (var i = 0; i < asked.length; i++) row[i]], asked),
      ),
    ),
  ];
}

/// The aggregates of a group a `having` compares, each a condition the
/// group meets to be read.
///
/// A condition on a count or a sum cannot go in `where`, which runs
/// before the rows are grouped. Without `HAVING`, every group is read and
/// sorted out in Dart, past `maxRows` for a table of many customers.
///
/// [count], [countDistinct], [sum] and [sumDecimal] each answer a
/// [HavingValue], compared by `eq`, `gt`, `gte`, `lt` or `lte` with a value
/// of the type of the aggregate, sent as a parameter. The comparisons
/// written in one `having`, joined by a cascade, are joined by `AND`.
///
/// The aggregates are compared inside the function given to `having`.
///
/// ```dart
/// orderTable.all
///     .groupBy((o) => o.ownerId)
///     .having((h) => h.count().eq(1)..sum((o) => o.total).gt(5))
///     .select((g) => g.value((o) => o.ownerId));
/// ```
final class Having<W extends Where<W>> {
  /// The comparisons of one `having`, over the typed columns [_columns]
  /// builds.
  Having._(this._columns);

  /// A new set of the typed columns of the table.
  final W Function() _columns;

  /// The conditions written so far, in order.
  final List<_GroupCondition> _conditions = [];

  /// How many rows the group holds.
  HavingValue<W, int> count() =>
      HavingValue._(this, const _Aggregate.count(), (v) => v);

  /// How many distinct values that are not null the column [column] names
  /// holds in the group.
  HavingValue<W, int> countDistinct(Field<W, Object?> Function(W o) column) =>
      HavingValue._(
        this,
        _Aggregate.countDistinct(column(_columns()).name),
        (v) => v,
      );

  /// The sum of the column [column] names over the group, zero over no
  /// value.
  HavingValue<W, V> sum<V extends num>(
    OrderedField<W, V?> Function(W o) column,
  ) => HavingValue._(this, _Aggregate.sum(column(_columns()).name), (v) => v);

  /// The exact sum of the `numeric` column [column] names over the group.
  HavingValue<W, Decimal> sumDecimal(
    OrderedField<W, Decimal?> Function(W o) column,
  ) => HavingValue._(
    this,
    _Aggregate.sum(column(_columns()).name),
    (v) => v.toString(),
  );
}

/// An aggregate of a group, compared by a `having`.
///
/// The value an aggregate is compared with must have its type, an
/// `int` for a count, a [Decimal] for an exact sum, so that comparing a
/// count with a text does not compile.
///
/// Each aggregate of [Having] answers one. Each comparison adds a
/// condition to its [Having] and answers it, so the next aggregate follows
/// in the same cascade. The value is sent as a parameter, never written
/// into the SQL.
///
/// It is compared once.
///
/// ```dart
/// orderTable.all
///     .groupBy((o) => o.status)
///     .having((h) => h.sum((o) => o.total).gte(10000))
/// ```
final class HavingValue<W extends Where<W>, V> {
  /// The aggregate [_aggregate], whose comparisons go to [_having], each
  /// value turned into a parameter by [_encode].
  HavingValue._(this._having, this._aggregate, this._encode);

  /// The conditions this comparison adds to.
  final Having<W> _having;

  /// The aggregate compared.
  final _Aggregate _aggregate;

  /// The parameter a value compared with the aggregate is sent as: the
  /// value itself, or the text of a [Decimal], which keeps every digit.
  final Object? Function(V value) _encode;

  /// The groups whose aggregate equals [value].
  Having<W> eq(V value) => _add(ComparisonOperator.equal, value);

  /// The groups whose aggregate is above [value].
  Having<W> gt(V value) => _add(ComparisonOperator.greater, value);

  /// The groups whose aggregate is at least [value].
  Having<W> gte(V value) => _add(ComparisonOperator.greaterOrEqual, value);

  /// The groups whose aggregate is below [value].
  Having<W> lt(V value) => _add(ComparisonOperator.less, value);

  /// The groups whose aggregate is at most [value].
  Having<W> lte(V value) => _add(ComparisonOperator.lessOrEqual, value);

  /// Adds the comparison of the aggregate with [value] by [comparator].
  Having<W> _add(ComparisonOperator comparator, V value) {
    _having._conditions.add(
      _GroupCondition(_aggregate.expression, comparator, _encode(value)),
    );
    return _having;
  }
}

/// A condition on an aggregate of a group, written after `HAVING`.
final class _GroupCondition {
  /// The aggregate [expression] compared by [comparator] with [value].
  const _GroupCondition(this.expression, this.comparator, this.value);

  /// The SQL of the aggregate.
  final String expression;

  /// How the aggregate is compared.
  final ComparisonOperator comparator;

  /// The value compared with, sent as a parameter.
  final Object? value;
}

/// A span of time a `groupByTime` cuts a time to.
///
/// A count per day or a revenue per month groups rows by a span, not by
/// the exact instant, which would make one group per row.
///
/// The name of each value is the field `date_trunc` takes, and the
/// cut is made in UTC, the time zone of every connection, then cast back
/// to the type of the column so that it reads as the column does. A group
/// is read back by `time` with the same column and unit.
///
/// The same unit goes to `groupByTime` and to `time`.
///
/// ```dart
/// final perDay = await orderTable.all
///     .groupByTime((o) => o.createdAt, TimeUnit.day)
///     .select((g) => (day: g.time((o) => o.createdAt, TimeUnit.day), orders: g.count()));
/// ```
enum TimeUnit {
  /// The hour, minutes and seconds set to zero.
  hour,

  /// The day, at midnight.
  day,

  /// The week, from its Monday at midnight.
  week,

  /// The month, from its first day.
  month,

  /// The year, from its first of January.
  year,
}

/// What a group is made by: a column, or a time cut to a unit.
final class _GroupKey {
  /// The key named [label] in a group, written [sql].
  const _GroupKey(this.label, this.sql);

  /// The key of the column [field], as it is.
  factory _GroupKey.of(Field<Object?, Object?> field) =>
      _GroupKey(field.name, _qualified(field.name));

  /// The key of the time [field] of [table] cut to [unit], cast back to the
  /// type of its column so that it reads as the column does.
  factory _GroupKey.time(
    TableClient<dynamic, dynamic, dynamic, dynamic, dynamic> table,
    Field<Object?, Object?> field,
    TimeUnit unit,
  ) {
    final type = table.schema.columns
        .firstWhere((column) => column.name == field.name)
        .sqlType;
    return _GroupKey(
      timeLabel(field.name, unit),
      "date_trunc('${unit.name}', ${_qualified(field.name)})::$type",
    );
  }

  /// The label of the key of the column [name] cut to [unit].
  static String timeLabel(String name, TimeUnit unit) => '$name@${unit.name}';

  /// The name of the key in the values of a group.
  final String label;

  /// The SQL of the key, grouped by and read.
  final String sql;
}
