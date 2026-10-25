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

/// The conditions on a column that holds a list.
///
/// Each value is written by the encoder of an item, and the list travels as
/// one array parameter.
base mixin _ArrayConditions<W extends Where<W>, E> on _Column<W> {
  /// How one value of the list is written, or null when it travels as is.
  Object? Function(E value)? get _encodeItem;

  /// The rows whose list holds at least one of [values], `&&`.
  ///
  /// An empty [values] matches nothing, since no list shares a value with
  /// it. Throws an [ArgumentError] past [Field.maxInValues] values.
  ///
  /// ```dart
  /// everythingTable.where((e) => e.tags.hasAny(['sale', 'new']))
  /// ```
  W hasAny(Iterable<E> values) =>
      _where._add(_condition(ArrayOperator.overlaps, values));

  /// The rows whose list holds every one of [values], `@>`.
  ///
  /// An empty [values] matches every row whose list is not null, since every
  /// list holds the empty one. Throws an [ArgumentError] past
  /// [Field.maxInValues] values.
  W hasAll(Iterable<E> values) =>
      _where._add(_condition(ArrayOperator.contains, values));

  /// The comparison of the list with [values], each encoded, by [operator].
  ///
  /// Throws an [ArgumentError] past [Field.maxInValues] values.
  Condition _condition(ArrayOperator operator, Iterable<E> values) {
    final encode = _encodeItem;
    final list = _bounded([
      for (final value in values)
        if (encode == null) value else encode(value),
    ]);
    return ArrayComparison(name, operator, list);
  }
}

/// A column that holds a list of [E]: an array of numbers, texts, enums.
///
/// A list held in the row, such as the tags of an article, is read without a
/// join, and the question asked of it is whether it holds some values, not
/// whether it equals another list.
///
/// The field offers [hasAny], written `&&`, and [hasAll], written `@>`, both
/// served by a GIN index on the column. It keeps the equality of [Field],
/// which compares the whole list, order included.
///
/// The generated typed columns give one for each list field, and a condition
/// reads:
///
/// ```dart
/// everythingTable.where((e) => e.tags.hasAny(['red', 'blue']))
/// ```
final class ArrayField<W extends Where<W>, E> extends Field<W, List<E>>
    with _ArrayConditions<W, E> {
  /// The array column [name] of [where], whose JSON [decode] reads and each
  /// value of which [encodeItem] writes.
  ArrayField._(
    W where,
    String name,
    List<E> Function(Object? json) decode,
    Object? Function(E value)? encodeItem,
  ) : _encodeItem = encodeItem,
      super._(
        where,
        name,
        decode,
        encodeItem == null
            ? null
            : (List<E> values) => [
                for (final value in values) encodeItem(value),
              ],
      );

  @override
  final Object? Function(E value)? _encodeItem;
}

/// A column that holds a list of [E], or null.
final class NullableArrayField<W extends Where<W>, E> extends Field<W, List<E>?>
    with _NullChecks<W>, _ArrayConditions<W, E> {
  /// The array column [name] of [where] that accepts null, whose JSON
  /// [decode] reads and each value of which [encodeItem] writes.
  NullableArrayField._(
    W where,
    String name,
    List<E>? Function(Object? json) decode,
    Object? Function(E value)? encodeItem,
  ) : _encodeItem = encodeItem,
      super._(
        where,
        name,
        decode,
        encodeItem == null
            ? null
            : (List<E>? values) => [
                for (final value in values!) encodeItem(value),
              ],
      );

  @override
  final Object? Function(E value)? _encodeItem;
}
