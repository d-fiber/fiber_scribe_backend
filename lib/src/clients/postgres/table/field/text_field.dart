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

/// The searches of a text column, each taking its text literally.
///
/// Searching a text is the usual way a `LIKE` pattern takes a caller's
/// input, and a `%` or `_` typed in a search box then matches what it was
/// never meant to: `%`, `_` and `\` are escaped in every search. A value
/// that is null matches none of them.
base mixin _TextConditions<W extends Where<W>> on _Column<W> {
  /// The rows whose value starts with [prefix], taken literally, which a
  /// B-tree index serves.
  ///
  /// `%`, `_` and `\` in [prefix] are escaped, so a caller's input never
  /// becomes a pattern.
  W startsWith(String prefix) => _where._add(Prefix(name, prefix));

  /// The rows whose value holds [text] anywhere, taken literally.
  ///
  /// No B-tree index serves a text found in the middle, so on a large table
  /// it reads every row: a search box over many rows belongs to a
  /// `tsvector` column, which no field searches and `Postgres.unscopedSql`
  /// queries.
  W contains(String text) =>
      _where._add(Prefix.anywhere(name, text, ignoreCase: false));

  /// The rows whose value holds [text] anywhere, whatever the case of its
  /// letters, `ILIKE`.
  ///
  /// Like [contains], it reads every row of a large table.
  W containsIgnoringCase(String text) =>
      _where._add(Prefix.anywhere(name, text, ignoreCase: true));
}

/// A text column, ordered, and searched by prefix.
///
/// Searching a text is the usual way a `LIKE` pattern takes a caller's
/// input, and a `%` or `_` typed in a search box then matches what it was
/// never meant to. Each search here takes its text literally.
///
/// The field keeps the order of [OrderedField], by the collation of the
/// database. It adds [startsWith], which a B-tree index serves, and
/// [contains] and [containsIgnoringCase], which read every row of a large
/// table. `%`, `_` and `\` are escaped in every search.
///
/// The generated typed columns give one for each text field, and a search
/// reads:
///
/// ```dart
/// orderTable.where((o) => o.status.startsWith('refund'))
/// ```
final class TextField<W extends Where<W>, V extends String>
    extends OrderedField<W, V>
    with _TextConditions<W> {
  /// The text column [name] of [where], whose JSON [decode] reads.
  TextField._(super.where, super.name, super.decode, super.encode) : super._();
}

/// A text column that accepts null, searched as a [TextField] is; a null
/// value matches no search.
final class NullableTextField<W extends Where<W>, V extends String>
    extends NullableOrderedField<W, V>
    with _TextConditions<W> {
  /// The text column [name] of [where] that accepts null, whose JSON
  /// [decode] reads.
  NullableTextField._(
    super.where,
    super.name,
    super.decode,
    super.encode,
  ) : super._();
}
