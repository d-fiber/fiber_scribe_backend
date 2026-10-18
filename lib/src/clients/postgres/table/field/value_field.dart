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

part of 'field.dart';

/// A typed column compared for equality: a `uuid`, a boolean, an enum, a
/// network address.
///
/// A condition must send the value as the column stores it. Comparing
/// a Dart enum, a date or a `Duration` as Dart holds it would compare with
/// the wrong text, or fail in Postgres. The field carries the encoder of its
/// column, so every condition on it writes the same form, and its type [V]
/// refuses at compile time a value of another type.
///
/// The field compares with values through [eq], [neq] and [isIn], and with
/// another column of the same row through [eqColumn] and [neqColumn]. A
/// value of type [V] travels in SQL as a parameter, as the encoder of the
/// column writes it: a Dart enum by its name, a date by its day, a
/// `Duration` in seconds. Its kinds add what their type allows:
/// [OrderedField] an order, [TextField] a search, [ArrayField] and
/// [JsonField] their containment.
///
/// A generated [Where] answers one per column, and each condition answers
/// the [Where], for the next in cascade:
///
/// ```dart
/// orderTable.where((o) => o.id.isIn(ids)..ownerId.eq(customerId))
/// ```
base class Field<W extends Where<W>, V> extends _Column<W> {
  /// The column [name] of [where], whose JSON [decode] reads and whose
  /// values [encode] writes, or travel as they are when it is null.
  Field._(
    super.where,
    super.name,
    V Function(Object? json) decode,
    Object? Function(V value)? encode,
  ) : _decode = decode,
      _encode = encode;

  /// The most values [isIn] accepts, so that a list never grows a query
  /// without bound.
  static const int maxInValues = 1000;

  /// How a value of this column is read from the JSON of a row.
  final V Function(Object? json) _decode;

  /// How a value is written as a parameter, or null when it travels as is.
  final Object? Function(V value)? _encode;

  /// The value of this column in [json], as `to_jsonb` writes it.
  @internal
  V decode(Object? json) => _decode(json);

  /// The rows whose value equals the value of the column [other] of the
  /// same row; a null on either side matches nothing.
  W eqColumn(Field<W, V> other) =>
      _where._add(ColumnComparison(name, ComparisonOperator.equal, other.name));

  /// The rows whose value differs from the value of the column [other] of
  /// the same row; a null on either side matches nothing.
  W neqColumn(Field<W, V> other) => _where._add(
    ColumnComparison(name, ComparisonOperator.notEqual, other.name),
  );

  /// The rows whose value equals [value], or is null when [value] is null.
  W eq(V value) => _where._add(
    value == null
        ? NullCheck(name, isNull: true)
        : Comparison(name, ComparisonOperator.equal, _sql(value)),
  );

  /// The rows whose value differs from [value], or is not null when [value]
  /// is null.
  W neq(V value) => _where._add(
    value == null
        ? NullCheck(name, isNull: false)
        : Comparison(name, ComparisonOperator.notEqual, _sql(value)),
  );

  /// The rows whose value is one of [values].
  ///
  /// An empty list matches nothing. More than [maxInValues] values throw an
  /// [ArgumentError]: a list that long belongs in a table, not in a query.
  W isIn(Iterable<V> values) =>
      _isOneOf([for (final value in values) _sql(value)]);

  /// [value] as the parameter a condition sends: null as is, anything else
  /// through the encoder of the column.
  Object? _sql(V value) =>
      value == null ? null : (_encode == null ? value : _encode(value));
}

/// A typed column compared for equality, that accepts null.
final class NullableField<W extends Where<W>, V> extends Field<W, V?>
    with _NullChecks<W> {
  /// The column [name] of [where] that accepts null, whose JSON [decode]
  /// reads and whose values that are not null [encode] writes.
  NullableField._(
    W where,
    String name,
    V? Function(Object? json) decode,
    Object? Function(V value)? encode,
  ) : super._(
        where,
        name,
        decode,
        encode == null ? null : (V? value) => encode(value as V),
      );
}

/// A typed column that also has an order: a number, a date, a time, a
/// duration, a `numeric`.
///
/// A range on a column, such as the orders of a month or the totals above a
/// threshold, is the most frequent filter after equality, and it only makes
/// sense on a type that sorts. Kept to those types, `gt` on a boolean or a
/// `jsonb` column does not compile instead of failing in Postgres.
///
/// Its [gt], [gte], [lt] and [lte] compare with a value, sent as a
/// parameter, while [gtColumn] and its siblings compare with another column
/// of the same row and the same type. Each comparison is strict or not as
/// its name says, and a null on either side matches nothing, as in SQL. The
/// equality of [Field] stays.
///
/// The generated typed columns give one for each ordered field, and a range
/// reads:
///
/// ```dart
/// orderTable.where((o) => o.total.gte(1000)..createdAt.lt(cutoff))
/// ```
base class OrderedField<W extends Where<W>, V> extends Field<W, V> {
  /// The column [name] of [where], whose JSON [decode] reads and whose
  /// values [encode] writes.
  OrderedField._(super.where, super.name, super.decode, super.encode)
    : super._();

  /// The rows whose value is above [value].
  W gt(V value) =>
      _where._add(Comparison(name, ComparisonOperator.greater, _sql(value)));

  /// The rows whose value is at least [value].
  W gte(V value) => _where._add(
    Comparison(name, ComparisonOperator.greaterOrEqual, _sql(value)),
  );

  /// The rows whose value is below [value].
  W lt(V value) =>
      _where._add(Comparison(name, ComparisonOperator.less, _sql(value)));

  /// The rows whose value is at most [value].
  W lte(V value) => _where._add(
    Comparison(name, ComparisonOperator.lessOrEqual, _sql(value)),
  );

  /// The rows whose value is above the value of the column [other] of the
  /// same row.
  ///
  /// ```dart
  /// orderTable.where((o) => o.paidAt.gtColumn(o.dueAt))   // paid late
  /// ```
  W gtColumn(OrderedField<W, V> other) => _where._add(
    ColumnComparison(name, ComparisonOperator.greater, other.name),
  );

  /// The rows whose value is at least the value of the column [other].
  W gteColumn(OrderedField<W, V> other) => _where._add(
    ColumnComparison(name, ComparisonOperator.greaterOrEqual, other.name),
  );

  /// The rows whose value is below the value of the column [other].
  W ltColumn(OrderedField<W, V> other) =>
      _where._add(ColumnComparison(name, ComparisonOperator.less, other.name));

  /// The rows whose value is at most the value of the column [other].
  W lteColumn(OrderedField<W, V> other) => _where._add(
    ColumnComparison(name, ComparisonOperator.lessOrEqual, other.name),
  );
}

/// A typed column that has an order and accepts null.
base class NullableOrderedField<W extends Where<W>, V>
    extends OrderedField<W, V?>
    with _NullChecks<W> {
  /// The column [name] of [where] that accepts null, whose JSON [decode]
  /// reads and whose values that are not null [encode] writes.
  NullableOrderedField._(
    W where,
    String name,
    V? Function(Object? json) decode,
    Object? Function(V value)? encode,
  ) : super._(
        where,
        name,
        decode,
        encode == null ? null : (V? value) => encode(value as V),
      );
}
