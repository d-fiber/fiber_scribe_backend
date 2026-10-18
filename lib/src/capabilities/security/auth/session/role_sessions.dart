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

import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The open sessions of the accounts of one role, which a person lists to
/// recognise their own and closes one by one.
///
/// A person who sees a session they do not recognise, an unknown browser or
/// a city they never visited, closes it without signing out everywhere.
/// Every call checks that the account is of this role, as the devices do:
/// the sessions of all roles share one table.
///
/// A [Session] carries when it opened, when its owner last proved who they
/// are, when it was last refreshed, and the address and user agent of the
/// request that opened it, which the client wrote and which prove nothing.
/// Its refresh digest is a secret column that its `toJson` leaves out.
///
/// ```dart
/// final sessions = await Auth.user.sessions.of(AccountId(caller.id));
/// await Auth.user.sessions.revoke(AccountId(caller.id), sessions.last.id);
/// ```
final class RoleSessions {
  /// The sessions of accounts of [role].
  RoleSessions(this.role);

  /// The role whose sessions these are.
  final AuthClient role;

  /// The sessions of [accountId], the most recently refreshed first, a
  /// hundred at most; none when the account is not of this role.
  Future<List<Session>> of(AccountId accountId) async =>
      await _ofRole(accountId)
      ? AuthCapability.runtime.sessions.of(accountId)
      : const [];

  /// Closes the session [sessionId] of [accountId], and answers whether it
  /// was one of its sessions.
  ///
  /// A session of another account is left as it is, so a route that passes
  /// the identifier its caller sent cannot close someone else's, and an
  /// identifier that is not one scribe writes answers false. Its access
  /// tokens stop being accepted within ten seconds on every instance.
  Future<bool> revoke(AccountId accountId, SessionId sessionId) async =>
      await _ofRole(accountId) &&
      await AuthCapability.runtime.sessions.revokeOf(accountId, sessionId);

  /// Whether [accountId] names an account of this role.
  ///
  /// An [accountId] that is not an identifier scribe writes, such as a path
  /// segment a route passes as it came, names none, without a query.
  Future<bool> _ofRole(AccountId accountId) async =>
      Identifier.isValid(accountId) &&
      (await accountTable.find(accountId))?.role == role.name;
}
