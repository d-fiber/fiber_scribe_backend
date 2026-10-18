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

import 'package:scribe/src/capabilities/security/auth/account/change/account_change.dart';
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/capabilities/storage/database/database_capability.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The journal of `auth`, which keeps the trace of a move to another role.
const Logger _log = Logger('auth');

/// Moves [accountId] to [role], closes every session of the account, and
/// tells `AuthCapability.onRoleChanged`; the work of
/// `AuthCapability.changeRole`, whose comment says why every session
/// closes.
///
/// The account, its credentials and its tokens change in one transaction,
/// conditioned on the role read first. It answers [Changed];
/// [ChangeRefusal.invalidInput] for an account that does not exist or is
/// already in [role], or that left the role it was read in meanwhile; and
/// [ChangeRefusal.unavailable], changing nothing, when an account of
/// [role] already holds its email, its phone or its identity at a
/// provider. Throws an [ArgumentError] for a role `AuthCapability.open`
/// was not given.
///
/// ```dart
/// final result = await moveToRole(AccountId(id), Auth.admin);
/// ```
Future<AccountChange> moveToRole(AccountId accountId, AuthClient role) async {
  final runtime = AuthCapability.runtime;
  if (!identical(runtime.roles[role.name], role)) {
    throw ArgumentError.value(role.name, 'role', 'is not an open role');
  }
  final account = await accountTable.find(accountId);
  if (account == null || account.role == role.name) {
    return const ChangeRefused(ChangeRefusal.invalidInput);
  }
  final from = account.role;
  try {
    await DatabaseCapability.transaction(() async {
      final moved = await accountTable
          .where((o) => o.id.eq(accountId)..role.eq(from))
          .update((o) => o.role(role.name));
      if (moved case Rejected()) throw const _RoleTaken();
      if (moved case Written(value: 0)) throw const _RoleMoved();
      final credentials = await credentialTable
          .where((o) => o.accountId.eq(accountId))
          .update((o) => o.role(role.name));
      if (credentials case Rejected()) throw const _RoleTaken();
      await runtime.tokens.revoke(accountId, TokenPurpose.values.toSet());
      await runtime.sessions.revokeAll(accountId);
    });
  } on _RoleTaken {
    return const ChangeRefused(ChangeRefusal.unavailable);
  } on _RoleMoved {
    return const ChangeRefused(ChangeRefusal.invalidInput);
  }
  _log.info(
    'role changed',
    fields: {'account': accountId, 'from': from, 'to': role.name},
  );
  final callbacks = AuthCapability.callbacks;
  await callbacks.tell(
    callbacks.roleChanged,
    accountId,
    role.name,
    'role',
    previousRole: from,
  );
  return const Changed();
}

/// An account of the target role already holds what the account moved
/// carries, which rolls the move back.
final class _RoleTaken implements Exception {
  /// The exception that rolls a move to another role back.
  const _RoleTaken();
}

/// The account left the role it was read in before the move was written,
/// which rolls the move back.
final class _RoleMoved implements Exception {
  /// The exception that rolls a move to another role back.
  const _RoleMoved();
}
