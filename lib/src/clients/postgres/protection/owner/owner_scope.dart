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

import 'package:scribe/src/clients/postgres/errors/unscoped_access_error.dart';
import 'package:scribe/src/clients/postgres/schema/membership_schema.dart';
import 'package:scribe/src/clients/postgres/table/condition/condition.dart';
import 'package:scribe/src/types/scope/caller.dart';
import 'package:scribe/src/types/scope/request_scope.dart';
import 'package:scribe/src/types/scope/system.dart';

/// Whose rows a query on a table may reach.
///
/// A route that forgets a `WHERE owner_id = ...` hands the rows of every
/// account to any caller. The scope is decided when the query runs, from the
/// caller of the request, so the filter is written by the table and not by
/// each route, and code with no request behind it cannot reach owned rows by
/// accident.
///
/// A scope is one of four cases, [Unrestricted], [OwnedBy], [MemberOf] and
/// [OwnedByNobody]. Each case answers the condition of the rows it owns,
/// [ownedRows], and the row a write may send, [claim]; the table session
/// adds the rows a policy grants to both, and the row-level security of
/// Postgres, set through `RowScope`, checks the same thing a second time.
///
/// The table session resolves it before each statement:
///
/// ```dart
/// final scope = OwnerScope.resolve(
///   table: 'orders',
///   ownerColumn: 'owner_id',
///   unscoped: false,
/// );
/// // OwnedBy('owner_id', id) for a signed-in caller, OwnedByNobody otherwise
/// ```
sealed class OwnerScope {
  /// The base of the four cases, which carries nothing.
  const OwnerScope();

  /// The scope of a query on [table], whose owner column is [ownerColumn],
  /// or whose rows are shared among the members of a group by [members].
  ///
  /// A table that belongs to no one and has no policy, or a query marked
  /// unscoped, reaches every row. Otherwise an authenticated caller reaches
  /// its own rows, or those of its groups, any other caller none, and code
  /// running outside a request throws an [UnscopedAccessError]. A table
  /// with [hasPolicies] and no owner gives no row to anyone by ownership:
  /// its policies grant them.
  factory OwnerScope.resolve({
    required String table,
    required String? ownerColumn,
    required bool unscoped,
    MembershipSchema? members,
    bool hasPolicies = false,
  }) {
    final column = ownerColumn ?? members?.column;
    if (unscoped || (column == null && !hasPolicies)) {
      return const Unrestricted();
    }
    final scope = RequestScope.current;
    if (scope == null) throw UnscopedAccessError(table);
    return switch ((scope.caller, members, column)) {
      (AuthenticatedCaller(:final id), final membership?, _) => MemberOf(
        membership,
        id,
      ),
      (AuthenticatedCaller(:final id), null, final column?) => OwnedBy(
        column,
        id,
      ),
      _ => OwnedByNobody(column),
    };
  }

  /// Whether this scope reaches every row, so that a query adds no
  /// condition at all.
  bool get reachesEveryRow => false;

  /// The condition of the rows this scope reaches by ownership, to read, or
  /// to write when [write]; null when it owns none.
  ///
  /// The rows a policy grants are added by the table session, which reads
  /// them from the caller. A scope that [reachesEveryRow] answers null as
  /// well, since its query needs no condition.
  Condition? ownedRows({required bool write});

  /// [row], a row about to be written, as this scope lets it be written,
  /// or null when the write is refused.
  ///
  /// An owned row with no owner receives the caller, and one that names
  /// someone else is refused unless a policy grants the caller rows to
  /// write, which [granted] says. A row of a shared table names its group
  /// itself, and the row-level security checks that the caller is a member
  /// of it.
  ///
  /// ```dart
  /// const OwnedBy('owner_id', 'a1').claim({'id': 'o1'}, granted: false);
  /// // {'id': 'o1', 'owner_id': 'a1'}
  /// ```
  Map<String, Object?>? claim(
    Map<String, Object?> row, {
    required bool granted,
  });
}

/// A scope under which every row may be reached.
///
/// The scope of a table that belongs to no one and has no policy, and of a
/// query run `unscoped` with a [System] proof. The query adds no condition.
final class Unrestricted extends OwnerScope {
  /// The scope that reaches every row.
  const Unrestricted();

  @override
  bool get reachesEveryRow => true;

  @override
  Condition? ownedRows({required bool write}) => null;

  @override
  Map<String, Object?> claim(
    Map<String, Object?> row, {
    required bool granted,
  }) => row;
}

/// A scope under which only the rows of one owner may be reached.
///
/// The scope of a signed-in caller on a table with an owner column. A query
/// reads and writes the rows whose [column] holds [ownerId], plus those a
/// policy grants the caller, and a new row without an owner receives
/// [ownerId].
final class OwnedBy extends OwnerScope {
  /// The rows whose [column] holds [ownerId].
  const OwnedBy(this.column, this.ownerId);

  /// The owner column of the table.
  final String column;

  /// The identifier of the account whose rows may be reached.
  final String ownerId;

  @override
  Condition ownedRows({required bool write}) => OwnedRows(column, ownerId);

  @override
  Map<String, Object?>? claim(
    Map<String, Object?> row, {
    required bool granted,
  }) => switch (row[column]) {
    null => {...row, column: ownerId},
    final owner when owner == ownerId || granted => row,
    _ => null,
  };
}

/// A scope under which no row is reached by ownership: the caller owns
/// nothing.
///
/// The scope of a caller that is not signed in, inside a request, on an owned
/// or shared table, and of every caller on a table that has policies and no
/// owner. Only the rows a policy grants are reached, and a write is refused
/// unless a policy grants it.
final class OwnedByNobody extends OwnerScope {
  /// The scope of a caller that owns no row of a table owned through
  /// [column], or of any caller on a table with no owner.
  const OwnedByNobody(this.column);

  /// The owner column of the table, or null for a table with no owner.
  final String? column;

  @override
  Condition? ownedRows({required bool write}) => null;

  @override
  Map<String, Object?>? claim(
    Map<String, Object?> row, {
    required bool granted,
  }) => granted ? row : null;
}

/// A scope under which only the rows of the groups one account is a member
/// of may be reached.
///
/// The scope of a signed-in caller on a table declared with `@Members`, whose
/// rows belong to a group rather than to an account. A query reaches the rows
/// of every group [accountId] is a member of, as [membership] says.
final class MemberOf extends OwnerScope {
  /// The rows shared by [membership] with the groups of [accountId].
  const MemberOf(this.membership, this.accountId);

  /// How the rows are shared.
  final MembershipSchema membership;

  /// The identifier of the account whose groups may be reached.
  final String accountId;

  @override
  Condition ownedRows({required bool write}) =>
      GroupMembership(membership, accountId, write: write);

  @override
  Map<String, Object?> claim(
    Map<String, Object?> row, {
    required bool granted,
  }) => row;
}
