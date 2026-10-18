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

/// The rows whose [column] holds, or does not hold when [exists] is false,
/// a value of the column [target] of the rows of another [table] that meet
/// every one of [conditions]: the condition on a relation.
///
/// It is written `t.column IN (SELECT target FROM table AS t WHERE ...)`,
/// the other table under the alias of the query so that its conditions, its
/// owner filter included, are written as on its own query. The other table
/// is filtered as the query is, under the owner filter of the caller or past
/// it with the same proof, and leaves out its rows marked deleted.
///
/// With [exists] false, it writes `NOT IN` and leaves out the related rows
/// whose [target] is null: a single null in the list would make `NOT IN`
/// match no row at all.
final class RelatedRows extends Condition {
  /// The rows whose [column] is, or is not when not [exists], a [target]
  /// of the rows of [table] that meet [conditions].
  const RelatedRows({
    required this.table,
    required this.column,
    required this.target,
    required this.conditions,
    this.exists = true,
  });

  /// The table of the related rows.
  final TableClient<dynamic, dynamic, dynamic, dynamic, dynamic> table;

  /// The column of the rows filtered that holds the values compared, such as
  /// `id` for the orders that have a line.
  final String column;

  /// The column of [table] whose values are compared, such as `order_id`
  /// in the lines.
  final String target;

  /// The conditions the related rows meet, all of them; empty for any
  /// related row.
  final List<Condition> conditions;

  /// Whether a related row is required, rather than refused.
  final bool exists;

  @override
  void writeTo(SqlStatement statement) {
    if (table.schema.guarded || table.schema.view != null) {
      statement.scoped = true;
    }
    final inner = [
      ...conditions,
      ?table.readReach(statement.system),
      if (table.schema.deletedAt case final column?)
        NullCheck(column, isNull: true),
      if (!exists) NullCheck(target, isNull: false),
    ];
    statement
      ..writeAliasedColumn(column)
      ..write(exists ? ' IN (SELECT ' : ' NOT IN (SELECT ')
      ..writeIdentifier(target)
      ..write(' FROM ')
      ..writeIdentifier(table.name)
      ..write(' AS ${SqlStatement.tableAlias}');
    if (inner.isNotEmpty) {
      statement.write(' WHERE ');
      Conjunction(inner).writeTo(statement);
    }
    statement.write(')');
  }
}
