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
import 'package:scribe/src/types/scope/caller.dart';

/// Whose rows a statement may reach, as the row-level security of Postgres
/// reads it from the settings `fiber.owner` and `fiber.scope`.
///
/// The policy of an owned table lets a row through when `fiber.scope` is
/// `system`, or when its owner column equals `fiber.owner`, and with neither
/// set it lets nothing through. That is the second barrier behind the owner
/// filter the queries write: a statement the filter misses still reaches
/// only the rows of its owner.
///
/// A scope is one of three cases, [OwnerRowScope], [SystemRowScope] and
/// [NobodyRowScope], each carrying only what it reaches with. Each case
/// says the values of `fiber.owner`, `fiber.scope` and `fiber.role` in its
/// [settings], which `Postgres.execute` sets with `set_config(..., true)`,
/// for the transaction of the statement only, so that a connection the
/// pool hands to the next request carries none of them. An empty setting
/// stands for null.
///
/// One is built from the caller of the request, or for the system:
///
/// ```dart
/// await Postgres.execute(sql, parameters, scope: RowScope.of(caller));
/// await Postgres.execute(sql, parameters, scope: const RowScope.system());
/// ```
@internal
@immutable
sealed class RowScope {
  /// The base of the three cases, which carries nothing.
  const RowScope();

  /// The rows of the account [owner], whose role is [role], and the rows
  /// the policies grant it.
  const factory RowScope.owner(String owner, {String? role}) = OwnerRowScope;

  /// Every row, for code that proved it serves no account.
  const factory RowScope.system() = SystemRowScope;

  /// No row of an owned table, only those a policy grants to anyone.
  const factory RowScope.nobody() = NobodyRowScope;

  /// The scope of [caller]: its account when it is signed in to one,
  /// nobody otherwise.
  factory RowScope.of(Caller? caller) => switch (caller) {
    AuthenticatedCaller(:final id, :final role) => RowScope.owner(
      id,
      role: role,
    ),
    _ => const RowScope.nobody(),
  };

  /// The settings this scope gives the statement, `fiber.owner`,
  /// `fiber.scope` and `fiber.role` with their values, empty for null.
  ///
  /// ```dart
  /// const RowScope.system().settings;
  /// // [(ScopeSetting.owner, ''), (ScopeSetting.scope, 'system'), (ScopeSetting.role, '')]
  /// ```
  List<(String, String)> get settings;
}

/// The rows of one account, and those the policies grant it.
///
/// The scope of a signed-in caller: the policy of an owned table lets
/// through the rows whose owner column holds [owner], and a policy that
/// grants rows to a role reads [role].
final class OwnerRowScope extends RowScope {
  /// The rows of the account [owner], whose role is [role].
  const OwnerRowScope(this.owner, {this.role});

  /// The identifier of the account whose rows are reached.
  final String owner;

  /// The role of [owner], which a policy may grant rows to, or null.
  final String? role;

  @override
  List<(String, String)> get settings => [
    (ScopeSetting.owner, owner),
    (ScopeSetting.scope, ''),
    (ScopeSetting.role, role ?? ''),
  ];
}

/// Every row, past the owner filter.
///
/// The scope of code that holds a `System` proof, or that the engine runs
/// for no account, such as a purge or the refresh of a view: `fiber.scope`
/// is `system`, which the policy of every owned table lets through.
final class SystemRowScope extends RowScope {
  /// The scope that reaches every row.
  const SystemRowScope();

  @override
  List<(String, String)> get settings => const [
    (ScopeSetting.owner, ''),
    (ScopeSetting.scope, 'system'),
    (ScopeSetting.role, ''),
  ];
}

/// No row of an owned table, only those a policy grants to anyone.
///
/// The scope of a caller that is not signed in to an account: every
/// setting is empty, so the policy of an owned table lets no owned row
/// through.
final class NobodyRowScope extends RowScope {
  /// The scope that reaches no owned row.
  const NobodyRowScope();

  @override
  List<(String, String)> get settings => const [
    (ScopeSetting.owner, ''),
    (ScopeSetting.scope, ''),
    (ScopeSetting.role, ''),
  ];
}
