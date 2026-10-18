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
import 'package:scribe/src/capabilities/storage/database/database_client.dart';
import 'package:scribe/src/clients/postgres/schema/on_change.dart';

/// A foreign key to the key of the table another `@database` function
/// declares.
///
/// A column that holds the key of another row, without a foreign key,
/// keeps pointing at a row that was deleted, and the join that reads it finds
/// nothing. Naming the declaring function rather than a table and a column
/// in text lets the compiler check it exists and the generator check the
/// rest.
///
/// The generator of `scribe_cli` reads the table and its key from the function
/// [table], and gives the column the Dart type of that key, such as
/// `CustomerId`, so a field cannot hold an identifier of another table. It
/// refuses a function that declares no table, a view, and a column of
/// another family than the key. Postgres then refuses a value that names no
/// row, and applies [onDelete] and [onUpdate].
///
/// The column that holds the key takes it as `references`:
///
/// ```dart
/// ..uuid('customerId', references: Ref(customers, onDelete: OnChange.cascade))
/// ..text('accountEmail', references: Ref(accounts, column: 'email'))
/// ```
@immutable
final class Ref {
  /// A reference to the key of the table [table] declares, or to its unique
  /// column of the field [column] when given.
  const Ref(
    this.table, {
    this.column,
    this.onDelete = OnChange.noAction,
    this.onUpdate = OnChange.noAction,
  });

  /// The function that declares the table pointed at.
  final TableDeclaration table;

  /// The field of the table pointed at, which is unique, or null for its
  /// key.
  final String? column;

  /// What a delete of the row pointed at does to this one.
  final OnChange onDelete;

  /// What a change of the key pointed at does to this one.
  final OnChange onUpdate;
}

/// The sharing of the rows of a table among the members of a group, on
/// the column that names the group.
///
/// A document of a team belongs to the team, not to the account that wrote
/// it. An owner column would hide it from the other members, and a filter
/// written by each route would forget one.
///
/// The table [table] declares holds the memberships: it has an owner column,
/// the account of a member, and a column that references the same table as
/// the shared column, the group. A caller reaches the rows of every group it
/// is a member of, in the code and in the row-level security of Postgres
/// alike, and a membership marked deleted grants nothing. With [role], the
/// field of the memberships that holds the role of a member as an enum,
/// every member reads, and only the members whose role is one of [writers]
/// insert, update and delete.
///
/// The column of the group takes it as `members`:
///
/// ```dart
/// ..uuid(
///   'teamId',
///   members: Members(teamMembers, role: 'role', writers: {TeamRole.editor}),
///   references: Ref(teams, onDelete: OnChange.cascade),
/// )
/// ```
@immutable
final class Members {
  /// The memberships held by the table [table] declares, the members of the
  /// roles [writers] in its field [role] the only ones to write when given.
  const Members(this.table, {this.role, this.writers = const {}});

  /// The function that declares the table of the memberships.
  final TableDeclaration table;

  /// The field of the memberships that holds the role of a member, or null
  /// for members who all read and write.
  final String? role;

  /// The values of the enum of [role] whose members write.
  final Set<Enum> writers;
}
