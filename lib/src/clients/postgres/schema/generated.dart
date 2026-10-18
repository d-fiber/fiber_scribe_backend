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

import 'package:meta/meta.dart';

/// A column whose value Postgres computes from the rest of the row, and
/// that the model never writes.
///
/// A value derived from other columns, such as an email in lowercase for a
/// lookup, a full name or a total, goes stale the first time a writer updates
/// one column and forgets the other. Computed by Postgres, it cannot disagree
/// with its sources, and an index on it serves the lookups.
///
/// The column is `GENERATED ALWAYS AS (...)`, stored by default, and the
/// draft and the update have no field for it. The typed forms name the
/// columns by their field, and the generator of `scribe_cli` writes them as
/// SQL, refusing a field the table does not have, a change of case on a
/// field that is not text, a concatenation of nothing and a sum of fewer
/// than two number fields. [Generated.new] takes SQL, which nothing checks,
/// and is the form the generated `ColumnSchema` holds.
///
/// A column of a `@database` function takes it, its method giving the type
/// of the result:
///
/// ```dart
/// ..text('emailKey', generated: Generated.lower('email'), unique: true)
/// ..text('fullName', generated: Generated.concat(['firstName', 'lastName'], separator: ' '))
/// ..integer('totalCents', generated: Generated.sum(['subtotalCents', 'taxCents']))
/// ```
@immutable
final class Generated {
  /// A column computed by the SQL [expression], stored on disk when
  /// [stored]: the last resort when no typed form says it.
  const Generated(String this.expression, {this.stored = true})
    : form = null,
      field = null,
      parts = const [],
      separator = '';

  /// The text of the column of [field] in lowercase, to find a value
  /// whatever its case.
  const Generated.lower(String this.field, {this.stored = true})
    : expression = null,
      form = 'lower',
      parts = const [],
      separator = '';

  /// The text of the column of [field] in uppercase.
  const Generated.upper(String this.field, {this.stored = true})
    : expression = null,
      form = 'upper',
      parts = const [],
      separator = '';

  /// The texts of the columns of [parts] one after the other, [separator]
  /// between two of them, each as text and empty when null.
  ///
  /// A null column counts as an empty text rather than through `concat`,
  /// which Postgres refuses in a computed column since it is not immutable.
  const Generated.concat(this.parts, {this.separator = '', this.stored = true})
    : expression = null,
      form = 'concat',
      field = null;

  /// The sum of the number columns of [parts].
  const Generated.sum(this.parts, {this.stored = true})
    : expression = null,
      form = 'sum',
      field = null,
      separator = '';

  /// The SQL expression over the other columns of the row; null for a
  /// typed form, which the generator of `scribe_cli` writes as SQL.
  final String? expression;

  /// The typed form: `lower`, `upper`, `concat` or `sum`; null for SQL.
  final String? form;

  /// The field of a [Generated.lower] or [Generated.upper], or null.
  final String? field;

  /// The fields of a [Generated.concat] or of a [Generated.sum]; empty
  /// otherwise.
  final List<String> parts;

  /// The text between two fields of a [Generated.concat]; empty otherwise.
  final String separator;

  /// Whether the value is computed once, at write time, and stored.
  final bool stored;
}
