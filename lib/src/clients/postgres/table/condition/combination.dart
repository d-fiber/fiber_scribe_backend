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

/// Rows that match every condition of a list, written between parentheses
/// and joined by `AND`.
///
/// The list holds at least one condition: an empty one writes `()`, which
/// Postgres refuses.
final class Conjunction extends Condition {
  /// The rows that match every one of [conditions].
  const Conjunction(this.conditions);

  /// The conditions that must all hold.
  final List<Condition> conditions;

  @override
  void writeTo(SqlStatement statement) =>
      _writeGroup(statement, conditions, ' AND ');
}

/// Rows that match at least one condition of a list, written between
/// parentheses and joined by `OR`.
///
/// The list holds at least one condition: an empty one writes `()`, which
/// Postgres refuses.
final class Disjunction extends Condition {
  /// The rows that match at least one of [conditions].
  const Disjunction(this.conditions);

  /// The conditions of which one must hold.
  final List<Condition> conditions;

  @override
  void writeTo(SqlStatement statement) =>
      _writeGroup(statement, conditions, ' OR ');
}

/// The rows that do not match a condition: those where it is false or
/// null, `(condition) IS NOT TRUE`, so that a row whose value is null is
/// kept rather than lost in the logic of three values of SQL.
final class Negation extends Condition {
  /// The rows that do not match [condition].
  const Negation(this.condition);

  /// The condition whose rows are left out.
  final Condition condition;

  @override
  void writeTo(SqlStatement statement) {
    statement.write('(');
    condition.writeTo(statement);
    statement.write(') IS NOT TRUE');
  }
}

/// A condition that no row matches, such as membership in an empty list,
/// written `FALSE`.
///
/// It keeps a query valid where an empty `IN ()` would be a syntax error,
/// and lets a session that reaches no row still run its statement.
final class MatchesNothing extends Condition {
  /// The condition no row matches.
  const MatchesNothing();

  @override
  void writeTo(SqlStatement statement) => statement.write('FALSE');
}
