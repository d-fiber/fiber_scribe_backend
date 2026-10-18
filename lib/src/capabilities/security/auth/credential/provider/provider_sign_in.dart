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

import 'package:scribe/src/capabilities/security/auth/account/admission.dart';
import 'package:scribe/src/capabilities/security/auth/account/lifecycle/account_creation.dart';
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/contact/contact.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/apple/apple_tokens.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/identity_provider.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/verified_identity.dart';
import 'package:scribe/src/capabilities/security/auth/device/device_proof.dart';
import 'package:scribe/src/capabilities/security/auth/limits/auth_limits.dart';
import 'package:scribe/src/capabilities/security/auth/session/session_opening.dart';
import 'package:scribe/src/capabilities/security/auth/sign_in/sign_in_result.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// A nonce for one sign-in to [role] through a provider, from [device]
/// ([NonceIssued]), or a refusal when the caller tries too often.
///
/// A nonce the client drew itself would bind the identity token to nothing
/// the server can check twice: a token and its nonce copied together, from
/// a log or a compromised proxy, would open a session until the token
/// expires. This one is drawn by the server, kept as an HMAC for ten
/// minutes, held by the device that asked, and spent by the first sign-in
/// that presents it, so the same pair opens one session at most. A new
/// nonce for the same device replaces the one before. The limiter of the
/// caller counts each call as a sign-in.
///
/// ```dart
/// final issued = await providerNonceOf(role, device) as NonceIssued;
/// ```
Future<SignInResult> providerNonceOf(
  AuthClient role,
  DeviceProof device,
) async {
  if (await RateLimiter.port(
        AuthLimits.signInCaller(role.name),
        AuthLimits.callerBucket(),
      )
      case final Limited limited) {
    return SignInRefused.limited(limited);
  }
  return NonceIssued(
    await AuthCapability.runtime.tokens.challenge(
      role: role.name,
      purpose: TokenPurpose.providerNonce,
      deviceKey: device.id,
    ),
  );
}

/// Signs in to [role] with the identity token [provider] gave the client
/// for the sign-in of [nonce], the nonce [providerNonceOf] issued to
/// [device], which the client handed the provider, itself or as its
/// SHA-256.
///
/// The token is checked first, then the nonce is spent: a nonce the server
/// did not issue for this role and this device, already spent, or older
/// than ten minutes answers [SignInRefusal.invalidCredentials], and of two
/// requests that present the same pair at once, only one goes on. A token
/// that does not verify leaves the nonce in place, so a request that sends
/// garbage with a nonce it saw does not spend it for its owner.
///
/// A person already linked to an account of the role is signed in; an
/// identity is linked to one account per role, so the same person may hold
/// an account in two roles. A new person whose email an account of the
/// role already holds is linked to it only when
/// both the provider and the account have proven that email: linking an
/// account whose email was never proven would hand it to whoever created
/// it with someone else's address, waiting for its owner to arrive through
/// Google. Otherwise a new account is created, with [fields] given to the
/// sign-up of the role, in one transaction, and `AuthCapability.onAccountCreated`
/// is told.
///
/// When the project set a key of Sign in with Apple, a sign-in with Apple
/// also trades the authorization [code] of the same sign-in, with the
/// [redirectUri] a sign-in on the web named, for a refresh token, kept
/// sealed in the credential so that deleting the account revokes the
/// person's authorization at Apple. Without [code] it answers
/// [SignInRefusal.invalidInput]; a code Apple refuses, or issued for
/// another person, [SignInRefusal.invalidCredentials]. A sign-in refused
/// after the trade revokes the token it got.
///
/// The limiter of the caller counts every call. A null [provider], an
/// OpenID Connect provider the role does not name, a provider the project
/// has no client identifier for, or a token that does not verify, answers
/// [SignInRefusal.invalidCredentials]; a provider that cannot be reached
/// answers [SignInRefusal.providerUnavailable].
///
/// ```dart
/// final result = await signInWithProvider(role, IdentityProvider.apple, idToken, nonce, device, const {}, code: code);
/// ```
Future<SignInResult> signInWithProvider(
  AuthClient role,
  IdentityProvider? provider,
  String idToken,
  String nonce,
  DeviceProof device,
  Map<String, Object?> fields, {
  String? code,
  String? redirectUri,
}) async {
  final runtime = AuthCapability.runtime;
  if (await RateLimiter.port(
        AuthLimits.signInCaller(role.name),
        AuthLimits.callerBucket(),
      )
      case final Limited limited) {
    return SignInRefused.limited(limited);
  }
  final apple = switch (provider) {
    AppleProvider() => runtime.apple,
    _ => null,
  };
  if (apple != null && (code == null || code.isEmpty)) {
    return const SignInRefused(SignInRefusal.invalidInput);
  }
  final VerifiedIdentity identity;
  final AppleGrant? grant;
  try {
    final verifier = provider == null ? null : runtime.verifier(provider);
    final verified = await verifier?.verify(idToken, nonce: nonce);
    if (verified == null) {
      return const SignInRefused(SignInRefusal.invalidCredentials);
    }
    if (await runtime.tokens.spendChallenge(
          nonce,
          role: role.name,
          purpose: TokenPurpose.providerNonce,
          deviceKey: device.id,
        ) ==
        null) {
      return const SignInRefused(SignInRefusal.invalidCredentials);
    }
    identity = verified;
    grant = apple == null
        ? null
        : await apple.exchange(
            code!,
            clientId: identity.clientId,
            redirectUri: redirectUri,
          );
  } on CloudUnavailable {
    return const SignInRefused(SignInRefusal.providerUnavailable);
  }
  final kept = _AppleGrantKept(apple, identity.clientId, grant);
  if (apple != null && grant?.subject != identity.subject) {
    return kept.refuse(SignInRefusal.invalidCredentials);
  }
  final method = identity.provider.name;
  final linked = await credentialTable
      .where(
        (o) => o
          ..role.eq(role.name)
          ..provider.eq(method)
          ..subject.eq(identity.subject),
      )
      .one();
  if (linked != null) {
    final account = await accountTable.find(linked.accountId);
    if (account == null) {
      return kept.refuse(SignInRefusal.invalidCredentials);
    }
    if (kept.sealFor(account.id) case final secret?) {
      await credentialTable
          .where((o) => o.id.eq(linked.id))
          .update(
            (o) => o
              ..secret(secret)
              ..updatedAt(Clock.now()),
          );
    }
    return openSession(
      role,
      account,
      device,
      check: DeviceCheck.notice,
      method: method,
    );
  }
  final email = identity.emailVerified
      ? normalizeEmail(identity.email ?? '')
      : null;
  final holder = email == null
      ? null
      : await Contact.email.holder(role.name, email);
  final now = Clock.now();
  if (holder != null) {
    if (holder.emailVerifiedAt == null) {
      return kept.refuse(SignInRefusal.invalidCredentials);
    }
    final written = await credentialTable.insert(
      CredentialDraft(
        id: CredentialId(Identifier.next()),
        accountId: holder.id,
        role: role.name,
        provider: method,
        subject: identity.subject,
        secret: kept.sealFor(holder.id),
        updatedAt: now,
      ),
    );
    if (written case Rejected()) {
      return kept.refuse(SignInRefusal.invalidCredentials);
    }
    return openSession(
      role,
      holder,
      device,
      check: DeviceCheck.notice,
      method: method,
    );
  }
  final account = Account(
    id: AccountId(Identifier.next()),
    role: role.name,
    email: email,
    emailVerifiedAt: email == null ? null : now,
    createdAt: now,
  );
  if (await role.admission(account) case NotAdmitted(:final reason)) {
    return kept.refuse(SignInRefusal.notAdmitted, detail: reason);
  }
  final created = await createAccount(
    role,
    account,
    NewCredential(
      method,
      subject: identity.subject,
      secret: kept.sealFor(account.id),
    ),
    device,
    fields,
    method,
  );
  if (created is SignInRefused) await kept.drop();
  return created;
}

/// The refresh token a sign-in with Apple got for its authorization code,
/// on its way to the credential, or revoked when the sign-in is refused.
///
/// A token Apple handed out and the server did not keep could never be
/// revoked, so every refusal after the trade passes through [refuse].
final class _AppleGrantKept {
  /// The [grant] of [clientId] traded by [apple]; both null outside Apple
  /// or when the project set no key.
  const _AppleGrantKept(this.apple, this.clientId, this.grant);

  /// The calls to Apple, or null.
  final AppleTokens? apple;

  /// The client of the project the grant was issued to.
  final String clientId;

  /// The grant, or null.
  final AppleGrant? grant;

  /// The grant sealed for the credential of [accountId], or null when
  /// there is none.
  String? sealFor(AccountId accountId) => switch ((apple, grant)) {
    (final apple?, final grant?) => apple.seal(accountId, clientId, grant),
    _ => null,
  };

  /// Revokes the grant, when there is one.
  Future<void> drop() async {
    if ((apple, grant) case (final apple?, final grant?)) {
      await apple.revoke(clientId, grant.refreshToken);
    }
  }

  /// The refusal [refusal], with [detail], once the grant is revoked.
  Future<SignInResult> refuse(SignInRefusal refusal, {String? detail}) async {
    await drop();
    return SignInRefused(refusal, detail: detail);
  }
}
