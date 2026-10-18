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

import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/device/device_proof.dart';
import 'package:scribe/src/capabilities/security/auth/limits/auth_limits.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/auth_notice.dart';
import 'package:scribe/src/capabilities/security/auth/session/session_opening.dart';
import 'package:scribe/src/capabilities/security/auth/sign_in/sign_in_result.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';

/// Gives the second factor [code] for the ticket [challenge] of [role],
/// from the [device] that holds it, and answers how the sign-in ended.
///
/// [code] is the current code of the authenticator app, or, for an account
/// that already confirmed its app, one of its recovery codes. The ticket of
/// an enrollment takes the first code of the new app, confirms the app, and
/// opens the session with the recovery codes of the app, shown once.
///
/// The ticket stays in place until the code is right, so a mistyped code
/// costs nothing but a guess: five wrong ones a quarter of an hour block
/// the account's second factor, and the limiter of the caller counts each
/// call as a sign-in. Each guess is counted on the account before the code
/// is checked, and given back when it is right, so guesses sent at once
/// are bounded too. Once the code is right, the ban and the condition of
/// the role are asked again, since minutes may have passed, and the
/// session opens; an unknown device is trusted, the second factor being a
/// stronger proof than a code by email, and its owner gets the notice of a
/// new device. A recovery code spent sends the notice
/// [AuthNoticeKind.recoveryCodeUsed], and a confirmed app
/// [AuthNoticeKind.mfaEnabled].
Future<SignInResult> confirmSecondFactor(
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
  final runtime = AuthCapability.runtime;
  final token = await runtime.tokens.checkTicket(
    challenge,
    role: role.name,
    purposes: const {TokenPurpose.secondFactor, TokenPurpose.mfaEnrollment},
    deviceKey: device.id,
  );
  final accountId = token?.accountId;
  final account = accountId == null ? null : await accountTable.find(accountId);
  if (token == null || account == null || account.role != role.name) {
    return const SignInRefused(SignInRefusal.invalidCredentials);
  }
  final limit = AuthLimits.secondFactor(role.name);
  final bucket = AuthLimits.accountBucket(account.id);
  if (await RateLimiter.port(limit, bucket) case final Limited limited) {
    return SignInRefused.limited(limited);
  }
  final enrolling = token.purpose == TokenPurpose.mfaEnrollment;
  final factors = runtime.factors;
  final byApp = enrolling
      ? await factors.confirm(account.id, code)
      : await factors.verify(account.id, code);
  final byRecovery =
      !byApp && !enrolling && await factors.spendRecoveryCode(account.id, code);
  if (!byApp && !byRecovery) {
    return const SignInRefused(SignInRefusal.invalidCredentials);
  }
  await RateLimiter.refundPort(limit, bucket);
  if (!await runtime.tokens.remove(token.id)) {
    return const SignInRefused(SignInRefusal.invalidCredentials);
  }
  if (await refusalOf(role, account) case final refused?) return refused;
  final recoveryCodes = enrolling
      ? await factors.newRecoveryCodes(account.id)
      : null;
  if (enrolling) {
    await runtime.messages.notify(role, account, AuthNoticeKind.mfaEnabled);
  }
  if (byRecovery) {
    await runtime.messages.notify(
      role,
      account,
      AuthNoticeKind.recoveryCodeUsed,
    );
  }
  final method = switch (jsonDecode(token.payload ?? '{}')) {
    {'method': final String method} => method,
    _ => 'password',
  };
  return completeSession(
    role,
    account,
    device,
    check: DeviceCheck.notice,
    method: method,
    recoveryCodes: recoveryCodes,
  );
}
