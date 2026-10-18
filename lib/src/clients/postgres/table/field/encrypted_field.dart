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

/// A column that has no comparison: `json`, a point, a composite, or an
/// encrypted column without a blind index.
///
/// A condition on such a column would compile and then fail or lie: Postgres
/// has no equality on `json` nor on a point, and an encrypted value differs
/// at each write, so an equality on it never matches.
///
/// The field offers no condition at all. It exists so that every column of
/// the model has a getter, for an order or a selection that names it.
///
/// The generated typed columns give one, but there is nothing to call on it,
/// and a search on an encrypted value goes through a blind index, a
/// [BlindField]:
///
/// ```dart
/// orderTable.where((o) => o.apiToken.eq(token)); // does not compile
/// ```
final class OpaqueField<W extends Where<W>> extends _Column<W> {
  /// The column [name] of [where].
  OpaqueField._(super.where, super.name);
}

/// A column that has no comparison and accepts null.
///
/// Its only conditions are `isNull` and `isNotNull`.
final class NullableOpaqueField<W extends Where<W>> extends _Column<W>
    with _NullChecks<W> {
  /// The column [name] of [where].
  NullableOpaqueField._(super.where, super.name);
}

/// An encrypted column found by equality through its blind index.
///
/// The encryption gives the same value a different text at each write, so
/// the column itself cannot be compared. The blind index, a keyed hash of
/// the value held in a column of its own, is the same for the same value,
/// and finds the row without the database ever holding the value in clear.
///
/// Its [eq] and [isIn] compare the index of the value, never the value. The
/// column has no order, no range and nothing a `select` reads, since a hash
/// keeps neither. The key is `DATABASE_SEARCH_KEY`.
///
/// A column declared `searchable` gets one, and is searched as any other:
///
/// ```dart
/// articleTable.where((a) => a.code.eq('SUMMER-26'))
/// ```
base class BlindField<W extends Where<W>, V extends String> extends _Column<W> {
  /// The blind index column [name] of [where], whose values [blind] writes.
  BlindField._(super.where, super.name, String Function(V value) blind)
    : _blind = blind;

  /// The blind index of a value, as the column holds it.
  final String Function(V value) _blind;

  /// The rows whose value equals [value].
  W eq(V value) =>
      _where._add(Comparison(name, ComparisonOperator.equal, _blind(value)));

  /// The rows whose value is one of [values].
  ///
  /// An empty list matches nothing. Throws an [ArgumentError] past
  /// [Field.maxInValues] values.
  W isIn(Iterable<V> values) =>
      _isOneOf([for (final value in values) _blind(value)]);
}

/// An encrypted column found through its blind index, that accepts null.
final class NullableBlindField<W extends Where<W>, V extends String>
    extends BlindField<W, V>
    with _NullChecks<W> {
  /// The blind index column [name] of [where] that accepts null, whose
  /// values [blind] writes.
  NullableBlindField._(super.where, super.name, super.blind) : super._();
}
