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

/// The conditions on a `jsonb` column.
///
/// Both are operators a GIN index on the column serves, so a search inside
/// the documents of a large table needs no full scan once that index exists.
base mixin _JsonConditions<W extends Where<W>> on _Column<W> {
  /// The rows whose object has the key [key] at its top level, `?`.
  ///
  /// A key nested deeper is not found; a list matches when it holds [key]
  /// as a string item.
  W hasKey(String key) =>
      _where._add(JsonComparison(name, JsonOperator.hasKey, key));

  /// The rows whose value holds [json], `@>`: the same keys with the same
  /// values for an object, the same items for a list, at any depth.
  ///
  /// ```dart
  /// orderTable.where((o) => o.extra.includes({'gift': true}))
  /// ```
  ///
  /// Throws a [JsonUnsupportedObjectError] when [json] holds a value JSON
  /// cannot write; a model is written by its `toJson`, a [DateTime] in UTC.
  W includes(Object json) =>
      _where._add(JsonComparison(name, JsonOperator.contains, _jsonText(json)));
}

/// A `jsonb` column: a map, a list or a model, compared by its content.
///
/// A document kept whole, such as the extra fields of an order, is searched
/// by what it holds, since reading every row to look inside it in Dart would
/// carry the table over the network.
///
/// The field offers [hasKey], written `?`, and [includes], written `@>`,
/// both served by a GIN index on the column. It keeps the equality of
/// [Field], which compares the whole document as `jsonb` does, so the order
/// of the keys does not count.
///
/// The generated typed columns give one for each `jsonb` field, and a
/// condition reads:
///
/// ```dart
/// orderTable.where((o) => o.extra.includes({'gift': true}))
/// ```
final class JsonField<W extends Where<W>, V> extends Field<W, V>
    with _JsonConditions<W> {
  /// The `jsonb` column [name] of [where], whose JSON [decode] reads.
  JsonField._(W where, String name, V Function(Object? json) decode)
    : super._(where, name, decode, _jsonText);
}

/// A `jsonb` column that accepts null.
final class NullableJsonField<W extends Where<W>, V> extends Field<W, V?>
    with _NullChecks<W>, _JsonConditions<W> {
  /// The `jsonb` column [name] of [where] that accepts null, whose JSON
  /// [decode] reads.
  NullableJsonField._(W where, String name, V? Function(Object? json) decode)
    : super._(where, name, decode, _jsonText);
}
