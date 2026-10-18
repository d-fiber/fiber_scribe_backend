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
import 'package:scribe/src/clients/postgres/schema/membership_schema.dart';
import 'package:scribe/src/clients/postgres/schema/policy_schema.dart';
import 'package:scribe/src/clients/postgres/sql/sql_statement.dart';
import 'package:scribe/src/clients/postgres/table/table.dart';

part 'access.dart';
part 'combination.dart';
part 'comparison.dart';
part 'keyset.dart';
part 'related_rows.dart';
part 'structured_comparison.dart';

/// A filter on the rows of a table, built from a column.
///
/// A `WHERE` clause assembled from strings is where a caller's input turns
/// into SQL. A condition is a value that writes itself, so a query, the owner
/// filter and a relation all build the same clause from the same pieces, and
/// none of them concatenates text.
///
/// The family is closed. Each case writes itself into a statement, values as
/// parameters and names as checked identifiers, so there is no way to build a
/// condition that injects SQL. Conditions combine with `&` and `|`, and a
/// group is written between parentheses, so the combination keeps its
/// meaning whatever surrounds it.
///
/// A route never builds one directly: the fields of a `Where` add them, and
/// the owner filter adds its own. Inside this package, one can also be built
/// by hand:
///
/// ```dart
/// final open = const Comparison('status', ComparisonOperator.equal, 'open') &
///     const NullCheck('note', isNull: true);
/// open.writeTo(statement); // ("status" = $1 AND "note" IS NULL)
/// ```
@immutable
sealed class Condition {
  /// A condition, for the cases of this family.
  const Condition();

  /// The rows that match both this condition and [other].
  Condition operator &(Condition other) => Conjunction([this, other]);

  /// The rows that match this condition or [other].
  Condition operator |(Condition other) => Disjunction([this, other]);

  /// Writes this condition into [statement].
  @internal
  void writeTo(SqlStatement statement);
}

/// Writes [conditions] into [statement] between parentheses, joined by
/// [separator], `' AND '` or `' OR '`.
void _writeGroup(
  SqlStatement statement,
  List<Condition> conditions,
  String separator,
) {
  statement.write('(');
  for (final (index, condition) in conditions.indexed) {
    if (index > 0) statement.write(separator);
    condition.writeTo(statement);
  }
  statement.write(')');
}

/// The columns [condition] reads, or null when it reads more than columns
/// of its row, another table or the rights of its caller.
///
/// The realtime of a table compares these columns before and after an
/// update to tell whether a row of a filtered topic may have entered or
/// left the filter: a row whose columns read by the filter did not change
/// stayed where it was.
///
/// ```dart
/// columnsRead(Comparison('done', ComparisonOperator.equal, false)); // {done}
/// ```
@internal
Set<String>? columnsRead(Condition condition) => switch (condition) {
  Comparison(:final column) ||
  NullCheck(:final column) ||
  Membership(:final column) ||
  Prefix(:final column) ||
  ArrayComparison(:final column) ||
  JsonComparison(:final column) => {column},
  ColumnComparison(:final left, :final right) => {left, right},
  Negation(:final condition) => columnsRead(condition),
  Conjunction(:final conditions) ||
  Disjunction(:final conditions) => _columnsOfAll(conditions),
  MatchesNothing() => const {},
  OwnedRows() ||
  GrantedRows() ||
  GroupMembership() ||
  RelatedRows() ||
  Keyset() => null,
};

/// The columns every one of [conditions] reads, or null when one of them
/// reads more than columns.
Set<String>? _columnsOfAll(List<Condition> conditions) {
  final columns = <String>{};
  for (final condition in conditions) {
    final read = columnsRead(condition);
    if (read == null) return null;
    columns.addAll(read);
  }
  return columns;
}
