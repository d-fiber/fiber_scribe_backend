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
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/device/device_proof.dart';
import 'package:scribe/src/capabilities/security/auth/session/session_opening.dart';
import 'package:scribe/src/capabilities/security/auth/sign_in/sign_in_result.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/storage/database/database_capability.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The way into a new account that a sign-up writes with it: a password
/// hash, or an identity at Google, Apple or an OpenID Connect provider.
@immutable
final class NewCredential {
  /// The credential of [provider], `password`, `google`, `apple` or
  /// `openid:` and the name of a provider, naming
  /// the person [subject] there, with the [secret] it keeps.
  ///
  /// A password has no subject of its own: it is stored under the
  /// identifier of the account.
  const NewCredential(this.provider, {this.subject, this.secret});

  /// The provider, as the check of `__credentials__` names it.
  final String provider;

  /// The identifier of the person at the provider, null for a password.
  final String? subject;

  /// The hash of a password, the sealed refresh token of Apple, or null
  /// for Google and for Apple without a key of Sign in with Apple.
  final String? secret;
}

/// Creates [account] in [role] with [credential], writes the rows of the
/// project with [fields], trusts [device], opens a session, and tells
/// `AuthCapability.onAccountCreated` with [method].
///
/// Every way of creating an account ends here once the person is proven:
/// a sign-up by password, the code of a sign-up that proved its address,
/// and Google or Apple. The account, its credential, the rows of the role's
/// sign-up, the trust of the device and the session are written in one
/// transaction: a failure at any step leaves no account half written, and
/// what the role's sign-up threw is thrown again. In a role that requires a
/// second factor, no session is opened yet: the new account answers
/// `MfaEnrollmentRequired`, and its session opens once its first app is
/// confirmed. An address an account of the role took in the meantime
/// answers [SignInRefusal.unavailable]. The
/// admission of the role is the caller's to ask before, since it may cost
/// a call the caller wants to spend before hashing a password.
///
/// ```dart
/// final result = await createAccount(role, account, const NewCredential('password', secret: hash), device, fields, 'password');
/// ```
Future<SignInResult> createAccount(
  AuthClient role,
  Account account,
  NewCredential? credential,
  DeviceProof device,
  Map<String, Object?> fields,
  String method,
) async {
  final runtime = AuthCapability.runtime;
  try {
    final session = await DatabaseCapability.transaction(() async {
      if (await accountTable.insert(AccountDraft.of(account)) case Rejected()) {
        throw const _AddressTaken();
      }
      if (credential != null) {
        final written = await credentialTable.insert(
          CredentialDraft(
            id: CredentialId(Identifier.next()),
            accountId: account.id,
            role: role.name,
            provider: credential.provider,
            subject: credential.subject ?? account.id,
            secret: credential.secret,
            updatedAt: account.createdAt,
          ),
        );
        if (written case Rejected(:final refusal)) {
          throw StateError(
            'The credential could not be written: ${refusal.message}',
          );
        }
      }
      await role.signedUp(account, fields);
      if (role.requiresMfa) return null;
      final (trusted, token) = await runtime.devices.trust(account.id, device);
      return runtime.sessions.open(
        accountId: account.id,
        role: role.name,
        deviceId: trusted.id,
        deviceToken: token,
      );
    });
    final callbacks = AuthCapability.callbacks;
    await callbacks.tell(callbacks.created, account.id, role.name, method);
    if (session == null) {
      return (await secondFactorGate(role, account, device, method))!;
    }
    return SignedIn(session, created: true);
  } on _AddressTaken {
    return const SignInRefused(SignInRefusal.unavailable);
  }
}

/// The address of a new account already belongs to an account of its role.
final class _AddressTaken implements Exception {
  /// The exception that rolls the transaction of a sign-up back.
  const _AddressTaken();
}
