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
import 'package:scribe/src/capabilities/security/auth/contact/contact.dart';
import 'package:scribe/src/capabilities/security/auth/device/device_proof.dart';
import 'package:scribe/src/capabilities/security/auth/limits/auth_limits.dart';
import 'package:scribe/src/capabilities/security/auth/session/session_opening.dart';
import 'package:scribe/src/capabilities/security/auth/sign_in/sign_in_result.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The journal of `auth`, which names a password hashed again with the
/// current parameters.
const Logger _log = Logger('auth');

/// Signs in to [role] with [email] and [password], from [device]; the
/// work of `SignIn.password`.
///
/// The steps come in this order, each for a reason: the limiter of the
/// caller; the limiter of the person aimed at, which counts the attempt
/// before any password is tried, so that attempts sent at once are bounded
/// by its ten failures a quarter of an hour; the account of this role that
/// holds the address, an account of another role never being found; the
/// password, checked even for an unknown address against a decoy so that
/// both take the same time. A success gives its attempt back to the person
/// aimed at, so only failures stay counted. Then the hash is redone when
/// its parameters changed, and
/// come the ban, the admission of the role, the challenge of a device
/// not trusted yet, and the session.
///
/// ```dart
/// final result = await signInWithPassword(role, 'ada@example.com', 'a long password', device);
/// ```
Future<SignInResult> signInWithPassword(
  AuthClient role,
  String email,
  String password,
  DeviceProof device,
) async {
  final normalized = normalizeEmail(email);
  if (normalized == null) {
    return const SignInRefused(SignInRefusal.invalidCredentials);
  }
  if (await RateLimiter.port(
        AuthLimits.signInCaller(role.name),
        AuthLimits.callerBucket(),
      )
      case final Limited limited) {
    return SignInRefused.limited(limited);
  }
  final targetLimit = AuthLimits.signInTarget(role.name);
  final target = AuthLimits.targetBucket(normalized);
  if (await RateLimiter.port(targetLimit, target) case final Limited limited) {
    return SignInRefused.limited(limited);
  }
  final runtime = AuthCapability.runtime;
  final account = await Contact.email.holder(role.name, normalized);
  final credential = account == null
      ? null
      : await credentialTable
            .where(
              (o) => o.accountId.eq(account.id)..provider.eq('password'),
            )
            .one();
  final stored = credential?.secret;
  final verified = stored == null
      ? await runtime.hasher.verifyNothing(password).then((_) => false)
      : await runtime.hasher.verify(password, stored);
  if (!verified || account == null) {
    return const SignInRefused(SignInRefusal.invalidCredentials);
  }
  await RateLimiter.refundPort(targetLimit, target);
  if (runtime.hasher.needsRehash(stored!)) {
    final rehashed = await runtime.hasher.hash(password);
    await credentialTable
        .where((o) => o.id.eq(credential!.id))
        .update((o) => o.secret(rehashed)..updatedAt(Clock.now()));
    _log.info('password rehashed', fields: {'account': account.id});
  }
  return openSession(
    role,
    account,
    device,
    check: DeviceCheck.challenge,
    method: 'password',
  );
}
