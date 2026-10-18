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

/// The values a `select` reads, from one row or from a group of rows.
///
/// A list, a report or a dashboard often needs two columns or a count,
/// not every row as a model. Reading the models to keep two fields moves
/// every column over the wire; a string of SQL loses the types. Here each
/// value is read through the typed column, and the result has the type the
/// function returns, a record or a class, so a misspelt field does not
/// compile.
///
/// [value] and [time] read a value of the row or of the group;
/// [count], [countDistinct], [sum], [sumDecimal], [avg], [min] and [max]
/// read aggregates. The function given to `select` runs once to learn what
/// it reads, then once per row or group read, so it asks for the same
/// values every time: one that asks for another on some rows throws a
/// [StateError], never a wrong value. Without a group, it reads either
/// values, one entry per row, or only aggregates, one entry for all the
/// rows.
///
/// The function given to `select` returns a record of what to read.
///
/// ```dart
/// final byStatus = await orderTable.all
///     .groupBy((o) => o.status)
///     .select((g) => (
///       status: g.value((o) => o.status),
///       orders: g.count(),
///       total: g.sum((o) => o.total),
///     ));
/// ```
final class Selection<W extends Where<W>> {
  /// A selection over the typed columns [_columns] builds, whose values
  /// come from [_source].
  Selection._(this._columns, this._source);

  /// A new set of the typed columns of the table, which each read names
  /// its column from.
  final W Function() _columns;

  /// Where the values asked for come from: nowhere yet while the run only
  /// records, a row, or the aggregates of the query or of a group.
  final _SelectionSource _source;

  /// The aggregates asked so far by this run of the function, in order.
  final List<_Aggregate> _asked = [];

  /// The value of the column [column] names.
  ///
  /// ```dart
  /// orderTable.all.select((r) => (id: r.value((o) => o.id), total: r.value((o) => o.total)))
  /// ```
  ///
  /// In a `groupBy`, only a column the groups are made by has one value per
  /// group, and another throws a [StateError]. Without a group, it reads
  /// one entry per row, and an aggregate in the same function throws.
  V value<V>(Field<W, V> Function(W o) column) {
    final field = column(_columns());
    return field.decode(_source.valueOf(field.name));
  }

  /// The time the column [column] names cut to [unit], the value of a
  /// group made by `groupByTime` with the same column and unit.
  ///
  /// ```dart
  /// orderTable.all
  ///     .groupByTime((o) => o.createdAt, TimeUnit.month)
  ///     .select((g) => (month: g.time((o) => o.createdAt, TimeUnit.month), orders: g.count()))
  /// ```
  ///
  /// The time is in UTC. Throws a [StateError] outside such a group.
  DateTime time(
    OrderedField<W, DateTime?> Function(W o) column,
    TimeUnit unit,
  ) {
    final field = column(_columns());
    final label = _GroupKey.timeLabel(field.name, unit);
    final keys = _source.groupKeys;
    if (keys == null || !keys.containsKey(label)) {
      throw StateError(
        'No group is made by ${field.name} cut to the ${unit.name}: add '
        'groupByTime((o) => o.${field.name}, TimeUnit.${unit.name}).',
      );
    }
    return field.decode(keys[label])!;
  }

  /// How many rows there are, in the group or in the query.
  int count() =>
      _aggregate(const _Aggregate.count(), (value) => value! as int, 0);

  /// How many distinct values that are not null the column [column] names
  /// holds.
  ///
  /// ```dart
  /// orderTable.all.select((r) => r.countDistinct((o) => o.ownerId)) // customers who ordered
  /// ```
  int countDistinct(Field<W, Object?> Function(W o) column) => _aggregate(
    _Aggregate.countDistinct(column(_columns()).name),
    (value) => value! as int,
    0,
  );

  /// The sum of the column [column] names, zero over no row.
  ///
  /// Only a column of `int` or `double` has one: a date or a text does not
  /// compile here. Postgres sums as text so that no digit is lost; a sum
  /// past the range of an `int` throws a [FormatException].
  V sum<V extends num>(OrderedField<W, V?> Function(W o) column) => _aggregate(
    _Aggregate.sum(column(_columns()).name).asText(),
    (value) => _parseNumber<V>(value! as String),
    _parseNumber<V>('0'),
  );

  /// The exact sum of the `numeric` column [column] names, zero over no
  /// row.
  ///
  /// Read as text and parsed as a [Decimal], so a sum of prices loses no
  /// cent to a floating point.
  Decimal sumDecimal(OrderedField<W, Decimal?> Function(W o) column) =>
      _aggregate(
        _Aggregate.sum(column(_columns()).name).asText(),
        (value) => Decimal.parse(value! as String),
        Decimal.zero,
      );

  /// The mean of the column [column] names, or null when no row has a
  /// value.
  ///
  /// Rows whose value is null are left out of the mean, as Postgres does.
  double? avg<V extends num>(OrderedField<W, V?> Function(W o) column) {
    final name = column(_columns()).name;
    return _aggregate(
      _Aggregate('avg(${_qualified(name)})::float8', 'average of $name'),
      (value) => value as double?,
      null,
    );
  }

  /// The least value of the column [column] names, or null when no row has
  /// one.
  V? min<V>(OrderedField<W, V?> Function(W o) column) =>
      _extreme('min', column(_columns()));

  /// The greatest value of the column [column] names, or null when no row
  /// has one.
  V? max<V>(OrderedField<W, V?> Function(W o) column) =>
      _extreme('max', column(_columns()));

  /// The aggregate [function], `min` or `max`, of [field], read back as
  /// JSON and decoded by the column so that it has the type of the field.
  V? _extreme<V>(String function, OrderedField<W, V?> field) => _aggregate(
    _Aggregate(
      'to_jsonb($function(${_qualified(field.name)}))',
      '$function of ${field.name}',
    ),
    (value) => value == null ? null : field.decode(value),
    null,
  );

  /// [aggregate], the next one this run asks for, as [_source] answers it:
  /// [placeholder] while recording, its value read by [decode] afterwards.
  ///
  /// Throws a [StateError] when the source cannot answer it: a select that
  /// reads values per row, or an aggregate that is not the one asked at the
  /// same place while recording.
  A _aggregate<A>(
    _Aggregate aggregate,
    A Function(Object? value) decode,
    A placeholder,
  ) {
    final index = _asked.length;
    _asked.add(aggregate);
    return _source.aggregate(index, aggregate, decode, placeholder);
  }
}

/// An aggregate a selection or a `having` asked for, as SQL, and named for
/// an error.
///
/// The same aggregate is written the same way wherever it is asked, so a
/// count read by a `select` and a count compared by a `having` cannot drift
/// apart.
///
/// ```dart
/// _Aggregate.sum('total').asText().expression; // COALESCE(sum(t."total"), 0)::text
/// ```
final class _Aggregate {
  /// The aggregate written [expression], named [label] in an error.
  const _Aggregate(this.expression, this.label);

  /// How many rows there are, `count(*)`.
  const _Aggregate.count() : this('count(*)', 'count');

  /// How many distinct values that are not null the column [column] holds.
  _Aggregate.countDistinct(String column)
    : this('count(DISTINCT ${_qualified(column)})', 'distinct $column');

  /// The sum of the column [column], zero over no row rather than null.
  _Aggregate.sum(String column)
    : this('COALESCE(sum(${_qualified(column)}), 0)', 'sum of $column');

  /// The SQL of the aggregate, such as `count(*)`, read after `SELECT`.
  final String expression;

  /// The aggregate in words, such as `sum of total`, for the message of a
  /// [StateError].
  final String label;

  /// This aggregate read as text, so that a sum keeps every digit, which
  /// the driver would round through a floating point or overflow.
  _Aggregate asText() => _Aggregate('$expression::text', label);
}

/// The column [column] of the query's table, quoted and prefixed with its
/// alias, as an aggregate or a group key writes it.
String _qualified(String column) =>
    '${TableSession.alias}.${SqlIdentifier.quote(column)}';

/// The number Postgres wrote as [text], an [int] when [V] is `int` and a
/// [double] otherwise.
///
/// A sum is read as text so that no digit is lost, and the type argument
/// of the sum asked for says which number to parse it as.
///
/// ```dart
/// _parseNumber<int>('42'); // 42
/// _parseNumber<double>('0'); // 0.0
/// ```
///
/// Throws a [FormatException] for an `int` past its range.
V _parseNumber<V extends num>(String text) =>
    (<V>[] is List<int> ? int.parse(text) : double.parse(text)) as V;
