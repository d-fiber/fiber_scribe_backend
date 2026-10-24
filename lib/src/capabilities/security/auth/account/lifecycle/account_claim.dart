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
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';

/// Hands [accountId] to the person who just proved its address for the
/// first time, by a reset link or a sign-in code, and removes everything
/// the account gained before that proof.
///
/// An account made with a password and an address nobody proved may have
/// been made by someone else than the owner of that address, waiting for
/// the owner to arrive: whoever made it could add a passkey, an
/// authenticator app and its recovery codes, keep sessions and trusted
/// devices, and still sign in once the owner reset the password or signed
/// in by a code. When the address is proven this way, the proof is the only
/// thing known of the person, so its sessions close, and its credentials,
/// passwords and providers alike, its passkeys, its app and recovery codes,
/// its trusted devices and its pending tokens are removed; the flow that
/// proved the address then writes the proof, closes the sessions once
/// more, and sets the new password or opens the session of the code. A
/// sign-in of the maker under way meanwhile reads the account again once
/// its session is written (`completeSession`): it sees the proof and
/// closes its session, or its session was written before that last
/// closing. The link of `AuthCapability.requestEmailVerification`, the
/// step a password sign-up takes next, proves the address for the account
/// as it is and removes nothing.
///
/// Refusing a passkey or an app until the address is proven is set aside:
/// it would still leave the password, the sessions and the trusted devices
/// of whoever made the account in place after the owner signs in by a code.
///
/// ```dart
/// if (contact.provenAt(account) == null) await claimAccount(account.id);
/// ```
Future<void> claimAccount(AccountId accountId) async {
  final runtime = AuthCapability.runtime;
  await runtime.sessions.revokeAll(accountId);
  await pendingTokenTable.where((o) => o.accountId.eq(accountId)).delete();
  await credentialTable.where((o) => o.accountId.eq(accountId)).delete();
  await passkeyTable.where((o) => o.accountId.eq(accountId)).delete();
  await runtime.factors.remove(accountId);
  await deviceTable.where((o) => o.accountId.eq(accountId)).delete();
}
