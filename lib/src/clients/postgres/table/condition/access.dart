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

/// The rows whose owner [column] holds [ownerId], the column named under
/// the alias of the table so that a statement reading another relation
/// with the same columns stays unambiguous.
///
/// It is the owner filter a session adds to every query on an owned table,
/// written `t."owner_id" = $1`.
final class OwnedRows extends Condition {
  /// The rows of [ownerId].
  const OwnedRows(this.column, this.ownerId);

  /// The name of the owner column, checked when written.
  final String column;

  /// The identifier of the account whose rows are reached, sent as a
  /// parameter.
  final String ownerId;

  @override
  void writeTo(SqlStatement statement) {
    statement
      ..writeAliasedColumn(column)
      ..write(' = ')
      ..writeParameter(ownerId);
  }
}

/// The rows a [PolicySchema] grants by the value of its column, written as
/// the row-level security writes it.
///
/// It writes `t."published" IS TRUE` for a policy that grants the published
/// rows, so the query and Postgres keep the same rows.
final class GrantedRows extends Condition {
  /// The rows [policy] grants; it tests a column.
  const GrantedRows(this.policy);

  /// The policy, whose column and test are set: writing a policy without a
  /// column throws a [TypeError] on its null check.
  final PolicySchema policy;

  @override
  void writeTo(SqlStatement statement) {
    statement
      ..writeAliasedColumn(policy.column!)
      ..write(' ${policy.test!.sql}');
  }
}

/// The rows whose group, by [membership], is one [accountId] is a member
/// of.
///
/// It is the owner filter of a shared table, written
/// `t."team_id" IN (SELECT "team_id" FROM "team_members" WHERE "customer_id" = $1)`,
/// leaving out the memberships marked deleted when the membership table has
/// a `deletedAt` column. For a write, only the memberships whose role is one
/// of the writers count; a membership with a role column and no writer
/// reaches no row.
final class GroupMembership extends Condition {
  /// The rows of the groups of [accountId], only those it is a member of
  /// in a role that writes when [write].
  const GroupMembership(this.membership, this.accountId, {this.write = false});

  /// How the rows are shared: the group column of the rows, and the table,
  /// columns and writing roles of the memberships.
  final MembershipSchema membership;

  /// The identifier of the account whose groups are reached, sent as a
  /// parameter.
  final String accountId;

  /// Whether only the groups where [accountId] holds a role that writes
  /// are reached.
  final bool write;

  @override
  void writeTo(SqlStatement statement) {
    statement
      ..writeAliasedColumn(membership.column)
      ..write(' IN (SELECT ')
      ..writeIdentifier(membership.group)
      ..write(' FROM ')
      ..writeIdentifier(membership.table)
      ..write(' WHERE ')
      ..writeIdentifier(membership.member)
      ..write(' = ')
      ..writeParameter(accountId);
    if (membership.deletedAt case final column?) {
      statement
        ..write(' AND ')
        ..writeIdentifier(column)
        ..write(' IS NULL');
    }
    if (write && membership.role != null) {
      if (membership.writers.isEmpty) {
        statement.write(' AND FALSE');
      } else {
        statement
          ..write(' AND ')
          ..writeIdentifier(membership.role!)
          ..write('::text IN (');
        for (final (index, writer) in membership.writers.indexed) {
          if (index > 0) statement.write(', ');
          statement.writeParameter(writer);
        }
        statement.write(')');
      }
    }
    statement.write(')');
  }
}
