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
import 'package:scribe/src/types/scope/caller.dart';

/// The account and the session of [caller] when it is a session of an
/// account of [role] that is still open, or null.
///
/// A change of an account is asked by its owner, on a session: the route
/// passes `context.caller.account`, and this lookup refuses a caller of
/// another role, a caller proven by something else than a session, and a
/// session closed since its access token was issued.
///
/// ```dart
/// final (account, session) = await callerAccount(role, caller) ?? (throw ...);
/// ```
Future<(Account, SessionId)?> callerAccount(
  AuthClient role,
  AuthenticatedCaller caller,
) async {
  final sessionId = caller.sessionId;
  if (caller.role != role.name || sessionId == null) return null;
  final session = SessionId(sessionId);
  if (!await AuthCapability.runtime.sessions.isAlive(session)) return null;
  final account = await accountTable.find(AccountId(caller.id));
  return account == null || account.role != role.name
      ? null
      : (account, session);
}
