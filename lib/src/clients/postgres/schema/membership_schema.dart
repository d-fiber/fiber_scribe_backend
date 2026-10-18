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
import 'package:scribe/src/clients/postgres/protection/owner/scope_setting.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/clients/postgres/sql/sql_literal.dart';

/// How the rows of a table are shared among the members of a group: the
/// rows whose [column] names a group are reached by every account that
/// holds a row of [table] whose [group] names it and whose [member] names
/// the account.
///
/// A row that belongs to a team must reach every member of the team, which
/// an owner column cannot say. Written once from the `Members` of a column,
/// the same rule filters the queries of the code and the row-level security
/// of Postgres.
///
/// It holds the column of the shared table, the table of the memberships
/// and its two columns. It may also hold the soft delete of a membership,
/// which then grants nothing, and the role column with the roles that
/// write. [reachSql] is the condition Postgres reads, from `fiber.owner`.
///
/// The generated code sets it on `TableSchema.members`, never together
/// with `TableSchema.owner`:
///
/// ```dart
/// const sharing = MembershipSchema(
///   column: 'team_id',
///   table: 'team_members',
///   group: 'team_id',
///   member: 'account_id',
///   memberType: 'uuid',
///   role: 'role',
///   writers: ['editor'],
/// );
///
/// sharing.writersSql; // "role"::text IN ('editor')
/// ```
@immutable
final class MembershipSchema {
  /// The sharing of the group in [column], whose memberships are rows of
  /// [table]; without [role], every member reads and writes.
  const MembershipSchema({
    required this.column,
    required this.table,
    required this.group,
    required this.member,
    required this.memberType,
    this.deletedAt,
    this.role,
    this.writers = const [],
  });

  /// The column of the shared table that names the group.
  final String column;

  /// The table of the memberships.
  final String table;

  /// The column of [table] that names the group.
  final String group;

  /// The column of [table] that names the account of the member, its owner.
  final String member;

  /// The type of [member] as Postgres names it, `uuid` for an account of
  /// `auth`, which [reachSql] casts `fiber.owner` to so that the index of
  /// [member] serves the policy.
  final String memberType;

  /// The column that marks a membership deleted, which then grants nothing,
  /// or null.
  final String? deletedAt;

  /// The column of [table] that holds the role of a member, or null for
  /// members who all read and write.
  final String? role;

  /// The roles in [role] whose members write, by the names of the cases of
  /// the role enum; empty with a [role] means no member writes.
  final List<String> writers;

  /// The SQL condition of the rows of the groups `fiber.owner` is a member
  /// of, of a role that writes when [write] and [role] is set.
  ///
  /// It is a `column IN (SELECT group FROM table WHERE ...)`, which reads
  /// the memberships of the caller through the index of [member] and leaves
  /// out those marked deleted. With [asText], [member] is compared as text,
  /// as the policies of a database migrated before
  /// [ScopeSetting.matchSql] do, which `Postgres.verify` recognizes.
  String reachSql({required bool write, bool asText = false}) {
    final caller = asText
        ? ScopeSetting.owner.textMatchSql(member)
        : ScopeSetting.owner.matchSql(member, memberType);
    final roles = write ? writersSql : null;
    return '${SqlIdentifier.quote(column)} IN '
        '(SELECT ${SqlIdentifier.quote(group)} FROM '
        '${SqlIdentifier.quote(table)} WHERE $caller'
        '${deletedAt == null ? '' : ' AND ${SqlIdentifier.quote(deletedAt!)} IS NULL'}'
        '${roles == null ? '' : ' AND $roles'})';
  }

  /// The SQL condition of a membership whose role writes, or null when
  /// every member writes.
  ///
  /// With a [role] and no [writers], it is `FALSE`: the members only read.
  String? get writersSql {
    final column = role;
    if (column == null) return null;
    if (writers.isEmpty) return 'FALSE';
    final values = [
      for (final writer in writers) SqlLiteral.quote(writer),
    ];
    return '${SqlIdentifier.quote(column)}::text IN (${values.join(', ')})';
  }
}
