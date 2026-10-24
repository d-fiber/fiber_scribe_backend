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
import 'package:scribe/src/capabilities/security/auth/account/lifecycle/account_bans.dart';
import 'package:scribe/src/capabilities/security/auth/account/lifecycle/account_claim.dart';
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/device/device_proof.dart';
import 'package:scribe/src/capabilities/security/auth/device/devices.dart';
import 'package:scribe/src/capabilities/security/auth/limits/auth_limits.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/auth_notice.dart';
import 'package:scribe/src/capabilities/security/auth/sign_in/sign_in_result.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';

/// What a way in already knows of the device a session opens on, which
/// decides whether an unknown device is challenged, reported, or trusted.
///
/// ```dart
/// DeviceCheck.challenge.challengesUnknown; // true
/// DeviceCheck.proven.provesDevice; // true
/// ```
enum DeviceCheck {
  /// A password proved the person but nothing proved the device: an
  /// unknown device gets a code to confirm, or, when no code can be sent,
  /// its owner gets the notice of a new device.
  challenge(provesDevice: false, challengesUnknown: true),

  /// A provider proved the person with its own checks: an unknown device
  /// is trusted, and its owner gets the notice of a new device.
  notice(provesDevice: false, challengesUnknown: false),

  /// A code sent to the owner was confirmed from this very device: the
  /// device is proven, and nothing more is asked or sent.
  proven(provesDevice: true, challengesUnknown: false);

  /// A check that proves the device when [provesDevice], and challenges a
  /// device not trusted yet when [challengesUnknown].
  const DeviceCheck({
    required this.provesDevice,
    required this.challengesUnknown,
  });

  /// Whether the way in proved the device itself, which then counts as
  /// known.
  final bool provesDevice;

  /// Whether a device not trusted yet must confirm a code before its
  /// session opens.
  final bool challengesUnknown;
}

/// The last steps of every way in, once the account has proven who it is:
/// admission, the second factor, the device, then the session.
///
/// The ban comes before the condition of the role, so that no role ever
/// has to remember to check it ([refusalOf]). An account with an
/// authenticator app, or of a role that requires one, answers for its
/// second factor before anything else ([secondFactorGate]); the device and
/// the session follow ([completeSession]).
///
/// ```dart
/// final result = await openSession(role, account, device, check: DeviceCheck.challenge, method: 'password');
/// ```
Future<SignInResult> openSession(
  AuthClient role,
  Account account,
  DeviceProof device, {
  required DeviceCheck check,
  required String method,
}) async {
  if (await refusalOf(role, account) case final refused?) return refused;
  if (await secondFactorGate(role, account, device, method) case final gate?) {
    return gate;
  }
  return completeSession(role, account, device, check: check, method: method);
}

/// The refusal that keeps [account] out of [role] now, a ban then the
/// condition of the role, or null when it may enter.
Future<SignInRefused?> refusalOf(AuthClient role, Account account) async {
  final ban = await banReasonOf(account);
  if (ban != null) return SignInRefused(SignInRefusal.banned, detail: ban);
  if (await role.admission(account) case NotAdmitted(:final reason)) {
    return SignInRefused(SignInRefusal.notAdmitted, detail: reason);
  }
  return null;
}

/// The second factor [account] must give before a session of [role] opens
/// on [device], or null when it needs none.
///
/// An account with a confirmed authenticator app answers [MfaRequired]; an
/// account without one, in a role that requires it, answers
/// [MfaEnrollmentRequired] with the secret of a new app. Either carries a
/// ticket of five or ten minutes, held by [device], that keeps [method] for
/// the session it will open.
Future<SignInResult?> secondFactorGate(
  AuthClient role,
  Account account,
  DeviceProof device,
  String method,
) async {
  final runtime = AuthCapability.runtime;
  final payload = jsonEncode({'method': method});
  if (await runtime.factors.enabled(account.id)) {
    return MfaRequired(
      await runtime.tokens.ticket(
        role: role.name,
        purpose: TokenPurpose.secondFactor,
        accountId: account.id,
        deviceKey: device.id,
        payload: payload,
      ),
    );
  }
  if (!role.requiresMfa) return null;
  final (secret, uri) = await runtime.factors.start(
    account,
    issuer: runtime.issuerOf(role),
  );
  return MfaEnrollmentRequired(
    await runtime.tokens.ticket(
      role: role.name,
      purpose: TokenPurpose.mfaEnrollment,
      accountId: account.id,
      deviceKey: device.id,
      payload: payload,
    ),
    secret: secret,
    uri: uri,
  );
}

/// The device and the session of a sign-in whose person is proven: the
/// device is handled as [check] says, then the session opens, with the
/// [recoveryCodes] of an app the sign-in just confirmed.
///
/// The ban and the account are read again once the session is written. A
/// ban found then closes the session and answers [SignInRefusal.banned];
/// an account gone, moved to another role, or whose email or phone, or
/// their proof, changed since the sign-in read it closes the session and
/// answers [SignInRefusal.invalidCredentials]. Each of those writes its
/// row and then closes the sessions of the account, a ban as much as the
/// owner who proves an address and takes back an account someone else
/// made with it ([claimAccount]), so a change written while this sign-in
/// was under way either is seen here, or closes this session after it:
/// without the second reading, a sign-in that passed its checks just
/// before kept a session the change never saw.
///
/// An unknown device is challenged only when the role asks for it, the
/// mail can send the code, and the account has an email; five codes an
/// hour at most go to one account, after which the sign-in is refused as
/// too many attempts. An unknown device that opens a session without a code
/// sends its owner the notice [AuthNoticeKind.newDevice], with the address
/// and the user agent of the request, unless the role mutes it. A session
/// opened here tells `AuthCapability.onSignedIn` with [method].
Future<SignInResult> completeSession(
  AuthClient role,
  Account account,
  DeviceProof device, {
  required DeviceCheck check,
  required String method,
  List<String>? recoveryCodes,
}) async {
  final runtime = AuthCapability.runtime;
  final known =
      check.provesDevice ||
      await runtime.devices.standing(account.id, device) is TrustedDevice;
  final email = account.email;
  if (!known &&
      check.challengesUnknown &&
      role.challengesNewDevices &&
      email != null &&
      runtime.messages.canSend(TokenPurpose.signIn)) {
    if (await RateLimiter.port(
          AuthLimits.codeSent(role.name),
          AuthLimits.accountBucket(account.id),
        )
        case final Limited limited) {
      return SignInRefused.limited(limited);
    }
    final (challengeId, code) = await runtime.tokens.code(
      role: role.name,
      purpose: TokenPurpose.signIn,
      target: email,
      deviceKey: device.id,
      accountId: account.id,
    );
    await runtime.messages.send(
      role,
      TokenPurpose.signIn,
      email: email,
      secret: code,
      accountId: account.id,
    );
    return ChallengeRequired(challengeId);
  }
  final (trusted, token) = await runtime.devices.trust(account.id, device);
  final session = await runtime.sessions.open(
    accountId: account.id,
    role: role.name,
    deviceId: trusted.id,
    deviceToken: token,
  );
  final (current, ban) = await (
    accountTable.find(account.id),
    banReasonOf(account),
  ).wait;
  if (ban != null) {
    await runtime.sessions.revoke(session.sessionId);
    return SignInRefused(SignInRefusal.banned, detail: ban);
  }
  if (current == null || !_sameHolding(account, current)) {
    await runtime.sessions.revoke(session.sessionId);
    return const SignInRefused(SignInRefusal.invalidCredentials);
  }
  if (!known) {
    await runtime.messages.notify(role, account, AuthNoticeKind.newDevice);
  }
  final callbacks = AuthCapability.callbacks;
  await callbacks.tell(callbacks.signedIn, account.id, role.name, method);
  return SignedIn(session, recoveryCodes: recoveryCodes);
}

/// Whether [now], the account as read once its session was written, holds
/// what [before], the account the sign-in proved, held: the same role, the
/// same email and phone, proven at the same instants.
bool _sameHolding(Account before, Account now) =>
    before.role == now.role &&
    before.email == now.email &&
    before.emailVerifiedAt == now.emailVerifiedAt &&
    before.phone == now.phone &&
    before.phoneVerifiedAt == now.phoneVerifiedAt;
