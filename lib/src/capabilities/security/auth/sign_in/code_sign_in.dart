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

import 'dart:convert';

import 'package:scribe/src/capabilities/security/auth/account/admission.dart';
import 'package:scribe/src/capabilities/security/auth/account/lifecycle/account_claim.dart';
import 'package:scribe/src/capabilities/security/auth/account/lifecycle/account_creation.dart';
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/contact/contact.dart';
import 'package:scribe/src/capabilities/security/auth/device/device_proof.dart';
import 'package:scribe/src/capabilities/security/auth/limits/auth_limits.dart';
import 'package:scribe/src/capabilities/security/auth/session/session_opening.dart';
import 'package:scribe/src/capabilities/security/auth/sign_in/sign_in_result.dart';
import 'package:scribe/src/capabilities/security/auth/sign_up/sign_up.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// Sends the code that signs [raw], an address of [contact], in to
/// [role] from [device], or creates the account with [fields] when no
/// account of the role holds the address, and answers the challenge to
/// confirm.
///
/// It answers [ChallengeRequired] whether an account holds the address or
/// not, so a caller learns nothing of who has an account. A malformed
/// address, a phone outside the prefixes of the role, or fields that JSON
/// cannot keep answer [SignInRefusal.invalidInput]; a limiter that refuses
/// answers [SignInRefusal.tooManyAttempts]. Throws a [StateError] when
/// nothing can carry the code.
///
/// ```dart
/// await sendCode(role, Contact.phone, '+33612345678', device, const {});
/// ```
Future<SignInResult> sendCode(
  AuthClient role,
  Contact contact,
  String raw,
  DeviceProof device,
  Map<String, Object?> fields,
) async {
  final address = contact.normalize(role, raw);
  final payload = SignUp.pendingSignUp(null, fields);
  if (address == null || payload == null) {
    return const SignInRefused(SignInRefusal.invalidInput);
  }
  final limits = [
    (contact.callerLimit(role), AuthLimits.callerBucket()),
    ...contact.limitsOf(role, address),
  ];
  if (await AuthLimits.firstLimited(limits) case final Limited limited) {
    return SignInRefused.limited(limited);
  }
  final runtime = AuthCapability.runtime;
  final account = await contact.holder(role.name, address);
  final purpose = account == null
      ? contact.signUpPurpose
      : contact.signInPurpose;
  final (challenge, code) = await runtime.tokens.code(
    role: role.name,
    purpose: purpose,
    target: address,
    deviceKey: device.id,
    accountId: account?.id,
    payload: account == null ? payload : null,
  );
  await contact.deliver(
    runtime.messages,
    role,
    purpose,
    address: address,
    secret: code,
    accountId: account?.id,
  );
  return ChallengeRequired(challenge);
}

/// Confirms the [challenge] of [role] with [code], from the [device] it was
/// sent for, and answers how the sign-in ended.
///
/// A code of a new device opens its session; a code of a sign-in by email
/// or by SMS proves its address and opens a session on a trusted device; a
/// code of a sign-up creates its account. The limiter of the caller counts
/// each confirmation as a sign-in. A code takes five wrong guesses before
/// it is removed, and a code sent for another device stays in place for its
/// owner. A code sent to an address the account no longer holds opens
/// nothing, and a sign-up whose address an account took in the meantime
/// answers [SignInRefusal.unavailable].
Future<SignInResult> confirmCode(
  AuthClient role,
  String challenge,
  String code,
  DeviceProof device,
) async {
  if (await AuthLimits.firstLimited([
        (AuthLimits.signInCaller(role.name), AuthLimits.callerBucket()),
      ])
      case final Limited limited) {
    return SignInRefused.limited(limited);
  }
  final token = await AuthCapability.runtime.tokens.spendCode(
    PendingTokenId(challenge),
    code,
    role: role.name,
    purposes: _codes,
    deviceKey: device.id,
  );
  if (token == null) {
    return const SignInRefused(SignInRefusal.invalidCredentials);
  }
  final contact = Contact.provedBy(token.purpose);
  if (token.purpose == contact.signUpPurpose) {
    return _signedUp(role, contact, token, device);
  }
  final accountId = token.accountId;
  final account = accountId == null ? null : await accountTable.find(accountId);
  if (account == null ||
      account.role != role.name ||
      contact.addressOf(account) != token.target) {
    return const SignInRefused(SignInRefusal.invalidCredentials);
  }
  if (token.purpose == TokenPurpose.signIn) {
    return openSession(
      role,
      account,
      device,
      check: DeviceCheck.proven,
      method: 'password',
    );
  }
  return openSession(
    role,
    await _proven(account, contact),
    device,
    check: DeviceCheck.proven,
    method: contact.name,
  );
}

/// The purposes of the codes that [confirmCode] spends.
const Set<TokenPurpose> _codes = {
  TokenPurpose.signIn,
  TokenPurpose.signUp,
  TokenPurpose.emailSignIn,
  TokenPurpose.phoneSignIn,
  TokenPurpose.phoneSignUp,
};

/// [account] with the address of [contact] counted as proven, since a
/// code sent to it was just spent; it is as it was when already proven.
///
/// An address proven here for the first time hands the account to the
/// person who proved it, and removes what it gained before, its password
/// included ([claimAccount]): its owner sets a new one through
/// `passwords.set` if they want one. The sessions close once more after
/// the proof is written, so that a sign-in of whoever made the account,
/// under way meanwhile, keeps none: it either sees the proof once its
/// session is written, or loses its session here.
Future<Account> _proven(Account account, Contact contact) async {
  if (contact.provenAt(account) != null) return account;
  await claimAccount(account.id);
  final proven = switch (await contact.markProven(account, Clock.now())) {
    Written(value: [final row, ...]) => row,
    _ => account,
  };
  await AuthCapability.runtime.sessions.revokeAll(account.id);
  return proven;
}

/// Creates the account of the sign-up [token] of [contact] whose code was
/// just spent from [device], with the address the code proved, and the
/// password and fields the sign-up left waiting.
///
/// The admission of the role is asked again, since the account it answered
/// for did not exist yet.
Future<SignInResult> _signedUp(
  AuthClient role,
  Contact contact,
  PendingToken token,
  DeviceProof device,
) async {
  final pending = jsonDecode(token.payload ?? '{}');
  final (password, fields) = switch (pending) {
    {'password': final String hash, 'fields': final Map<String, Object?> f} => (
      hash,
      f,
    ),
    {'fields': final Map<String, Object?> f} => (null, f),
    _ => (null, const <String, Object?>{}),
  };
  final account = contact.newAccount(
    AccountId(Identifier.next()),
    role.name,
    token.target,
    Clock.now(),
  );
  if (await role.admission(account) case NotAdmitted(:final reason)) {
    return SignInRefused(SignInRefusal.notAdmitted, detail: reason);
  }
  return createAccount(
    role,
    account,
    password == null ? null : NewCredential('password', secret: password),
    device,
    fields,
    password == null ? contact.name : 'password',
  );
}
