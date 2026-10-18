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

part of 'condition.dart';

/// A column of a list compared with a list of values, by [operator]:
/// `&&` for one in common, `@>` for all of them.
///
/// Written `"tags" && $1`, the values as one array parameter. Both operators
/// are served by a GIN index on the column.
final class ArrayComparison extends Condition {
  /// The rows whose list [column] meets [operator] with [values].
  const ArrayComparison(this.column, this.operator, this.values);

  /// The name of the column checked.
  final String column;

  /// Whether the column shares a value with [values] or holds them all.
  final ArrayOperator operator;

  /// The values, each encoded as the column stores it, sent as one array
  /// parameter.
  final List<Object?> values;

  @override
  void writeTo(SqlStatement statement) {
    statement
      ..writeIdentifier(column)
      ..write(' ${operator.sql} ')
      ..writeParameter(values);
  }
}

/// A `jsonb` column compared with [value] by [operator]: `?` for a key it
/// has, `@>` for a value it holds.
///
/// The parameter is cast to `jsonb` for `@>` and to `text` for `?`, so that
/// Postgres picks the operator of `jsonb` whatever the type the driver
/// guesses.
final class JsonComparison extends Condition {
  /// The rows whose [column] meets [operator] with [value].
  const JsonComparison(this.column, this.operator, this.value);

  /// The name of the column checked.
  final String column;

  /// Whether the column has [value] as a key or holds it.
  final JsonOperator operator;

  /// The key, or the JSON text of the value.
  final String value;

  @override
  void writeTo(SqlStatement statement) {
    statement
      ..writeIdentifier(column)
      ..write(' ${operator.sql} ')
      ..writeParameter(value)
      ..write(operator.cast);
  }
}

/// How an array column is compared with a list of values.
enum ArrayOperator {
  /// The column shares at least one value with the list, `&&`.
  overlaps('&&'),

  /// The column holds every value of the list, `@>`.
  contains('@>');

  /// An operator written [sql].
  const ArrayOperator(this.sql);

  /// The operator in SQL.
  final String sql;
}

/// How a `jsonb` column is compared with a value, and the type its
/// parameter is cast to so that Postgres picks the operator of `jsonb`.
enum JsonOperator {
  /// The column has the text as a top-level key, `?`.
  hasKey('?', '::text'),

  /// The column holds the JSON value, `@>`.
  contains('@>', '::jsonb');

  /// An operator written [sql], its parameter cast with [cast].
  const JsonOperator(this.sql, this.cast);

  /// The operator in SQL.
  final String sql;

  /// The cast written after the parameter.
  final String cast;
}
