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

/// The operators a [Comparison] compares with, and the SQL each writes.
///
/// A closed list, so that no text from outside this package ever becomes an
/// operator in a query.
enum ComparisonOperator {
  /// The value equals.
  equal('='),

  /// The value differs.
  notEqual('<>'),

  /// The value is below.
  less('<'),

  /// The value is at most.
  lessOrEqual('<='),

  /// The value is above.
  greater('>'),

  /// The value is at least.
  greaterOrEqual('>=');

  /// The operator written [sql].
  const ComparisonOperator(this.sql);

  /// The SQL operator, such as `<=`.
  final String sql;
}

/// A column compared with a value, written `"total" >= $1`.
///
/// A null [value] matches no row, as `= NULL` does in SQL: a null is looked
/// for with a [NullCheck], which `Field.eq` writes in its place.
final class Comparison extends Condition {
  /// The rows whose [column] stands in [comparator] to [value].
  const Comparison(this.column, this.comparator, this.value);

  /// The name of the column compared.
  final String column;

  /// How the column is compared.
  final ComparisonOperator comparator;

  /// The value compared with, sent as a parameter, already encoded as the
  /// column stores it.
  final Object? value;

  @override
  void writeTo(SqlStatement statement) {
    statement
      ..writeIdentifier(column)
      ..write(' ${comparator.sql} ')
      ..writeParameter(value);
  }
}

/// A column compared with another column of the same row, written
/// `"paid_at" > "due_at"`.
///
/// A null on either side matches nothing.
final class ColumnComparison extends Condition {
  /// The rows whose [left] stands in [comparator] to [right].
  const ColumnComparison(this.left, this.comparator, this.right);

  /// The column on the left.
  final String left;

  /// How the columns are compared.
  final ComparisonOperator comparator;

  /// The column on the right.
  final String right;

  @override
  void writeTo(SqlStatement statement) {
    statement
      ..writeIdentifier(left)
      ..write(' ${comparator.sql} ')
      ..writeIdentifier(right);
  }
}

/// A column checked for null, written `"note" IS NULL` or
/// `"note" IS NOT NULL`.
final class NullCheck extends Condition {
  /// The rows whose [column] is null, or not null when [isNull] is false.
  const NullCheck(this.column, {required this.isNull});

  /// The name of the column checked.
  final String column;

  /// Whether the rows kept are those where the column is null.
  final bool isNull;

  @override
  void writeTo(SqlStatement statement) {
    statement
      ..writeIdentifier(column)
      ..write(isNull ? ' IS NULL' : ' IS NOT NULL');
  }
}

/// A column whose value is one of a list, written `"status" = ANY($1)` with
/// the list as one array parameter, so that a list of any length writes the
/// same statement text.
///
/// An empty list matches nothing; `Field.isIn` writes [MatchesNothing]
/// instead.
final class Membership extends Condition {
  /// The rows whose [column] is one of [values].
  const Membership(this.column, this.values);

  /// The name of the column checked.
  final String column;

  /// The accepted values, sent as one array parameter, at most
  /// `Field.maxInValues` of them when built by a field.
  final List<Object?> values;

  @override
  void writeTo(SqlStatement statement) {
    statement
      ..writeIdentifier(column)
      ..write(' = ANY(')
      ..writeParameter(values)
      ..write(')');
  }
}

/// A column of text that holds a literal text: at its start, or anywhere,
/// and with or without regard to case.
///
/// `%`, `_` and `\` in the text are escaped, so a caller's input never
/// becomes a pattern: `Prefix('status', 'paid_')` writes
/// `"status" LIKE $1 ESCAPE '\'` with `paid\_%` as the parameter.
///
/// A prefix search can use a B-tree index on the column only under the `C`
/// collation or a `text_pattern_ops` index; a search anywhere never can.
final class Prefix extends Condition {
  /// The rows whose [column] starts with [prefix].
  const Prefix(this.column, this.prefix) : _match = _TextMatch.start;

  /// The rows whose [column] holds [text] anywhere, ignoring case when
  /// [ignoreCase].
  const Prefix.anywhere(this.column, String text, {required bool ignoreCase})
    : prefix = text,
      _match = ignoreCase
          ? _TextMatch.anywhereIgnoringCase
          : _TextMatch.anywhere;

  /// The name of the column checked.
  final String column;

  /// The literal text; its pattern characters are escaped.
  final String prefix;

  /// Where the text stands and whether the case counts.
  final _TextMatch _match;

  /// Whether the text may stand anywhere, not only at the start.
  bool get anywhere => _match != _TextMatch.start;

  /// Whether the case of the letters is ignored, which only a search
  /// anywhere does.
  bool get ignoreCase => _match == _TextMatch.anywhereIgnoringCase;

  @override
  void writeTo(SqlStatement statement) {
    final literal = prefix
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    statement
      ..writeIdentifier(column)
      ..write(' ${_match.operator} ')
      ..writeParameter('${_match.lead}$literal%')
      ..write(r" ESCAPE '\'");
  }
}

/// Where a [Prefix] looks for its text, and whether the case counts.
///
/// A search at the start ignoring the case is not offered, so it is not a
/// value: two booleans would let it be written.
enum _TextMatch {
  /// At the start of the value, `LIKE 'text%'`.
  start('LIKE', ''),

  /// Anywhere in the value, `LIKE '%text%'`.
  anywhere('LIKE', '%'),

  /// Anywhere in the value, whatever the case, `ILIKE '%text%'`.
  anywhereIgnoringCase('ILIKE', '%');

  /// The match written [operator], its pattern opened by [lead].
  const _TextMatch(this.operator, this.lead);

  /// The operator of the match, `LIKE` or `ILIKE`.
  final String operator;

  /// What the pattern starts with before the text: `%` for a search
  /// anywhere, nothing for a prefix.
  final String lead;
}
