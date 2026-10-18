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

import 'package:scribe/src/capabilities/security/auth/crypto/digests.dart';
import 'package:scribe/src/http/rate_limit/rate_bucket.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limit.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';
import 'package:scribe/src/types/scope/request_scope.dart';

/// The limits of the authentication flows, all closed when Valkey cannot
/// measure them: without a measure, no password is tried.
///
/// They are counted through `RateLimiter.port`, in Valkey once the
/// generated server opened the limiter, in the memory of the process
/// otherwise. A limit of failures only counts each attempt before it is
/// checked, and `RateLimiter.refundPort` gives the call back once it
/// succeeded: a peek before the check would let every attempt sent at once
/// read the same allowance.
///
/// Each flow counts two buckets: the caller's address, which protects the
/// service, and the digest of the account it aims at, which protects that
/// person from a third party hammering it. A limit on addresses keeps a low
/// ceiling, since an address is shared by an office or a school.
abstract final class AuthLimits {
  /// Sign-in attempts from one address.
  static RateLimit signInCaller(String role) => RateLimit(
    key: 'auth:$role:sign-in:caller',
    limit: 10,
    window: const Duration(minutes: 1),
    maxPenalty: const Duration(minutes: 15),
    failOpen: false,
  );

  /// Failed sign-ins against one account; a sign-in that succeeds gives
  /// its attempt back, so it costs its target nothing.
  static RateLimit signInTarget(String role) => RateLimit(
    key: 'auth:$role:sign-in:target',
    limit: 10,
    window: const Duration(minutes: 15),
    penalty: const Duration(minutes: 15),
    maxPenalty: const Duration(hours: 1),
    failOpen: false,
  );

  /// Sign-ups from one address, tighter than sign-ins: a sign-up sends an
  /// email, so it costs and reaches someone.
  static RateLimit signUpCaller(String role) => RateLimit(
    key: 'auth:$role:sign-up:caller',
    limit: 5,
    window: const Duration(minutes: 15),
    penalty: const Duration(minutes: 15),
    maxPenalty: const Duration(hours: 1),
    failOpen: false,
  );

  /// Sign-ups for one address.
  static RateLimit signUpTarget(String role) => RateLimit(
    key: 'auth:$role:sign-up:target',
    limit: 3,
    window: const Duration(minutes: 15),
    penalty: const Duration(minutes: 15),
    maxPenalty: const Duration(minutes: 15),
    failOpen: false,
  );

  /// Sign-in codes sent to one account, keyed on the account.
  ///
  /// A code takes five guesses before it is removed, and only the last one
  /// sent works, so this limit bounds the guesses against an account: five
  /// codes an hour give twenty-five guesses, one chance in forty thousand
  /// to find a code of six digits. It also keeps someone who knows the
  /// password from flooding the owner's inbox with codes.
  static RateLimit codeSent(String role) => RateLimit(
    key: 'auth:$role:code:target',
    limit: 5,
    window: const Duration(hours: 1),
    penalty: const Duration(hours: 1),
    maxPenalty: const Duration(hours: 6),
    failOpen: false,
  );

  /// Wrong current passwords given to change the password of one account,
  /// or to prove its owner again, keyed on the account: a stolen access
  /// token must not let its holder guess the password at will.
  static RateLimit passwordChange(String role) => RateLimit(
    key: 'auth:$role:password-change:target',
    limit: 5,
    window: const Duration(minutes: 15),
    penalty: const Duration(minutes: 15),
    maxPenalty: const Duration(hours: 1),
    failOpen: false,
  );

  /// Email proofs sent to one account, keyed on the account, so that a
  /// route exposing the request cannot flood an inbox.
  static const RateLimit emailVerification = RateLimit(
    key: 'auth:email-verification:target',
    limit: 3,
    window: Duration(minutes: 15),
    penalty: Duration(minutes: 15),
    maxPenalty: Duration(hours: 1),
    failOpen: false,
  );

  /// Sign-in codes asked from one address, tighter than sign-ins with a
  /// password: each one sends an email.
  static RateLimit emailCodeCaller(String role) => RateLimit(
    key: 'auth:$role:email-code:caller',
    limit: 10,
    window: const Duration(minutes: 15),
    penalty: const Duration(minutes: 15),
    maxPenalty: const Duration(hours: 1),
    failOpen: false,
  );

  /// Sign-in codes sent to one address, keyed on its digest, whether an
  /// account holds it or not: five an hour bound the guesses against it
  /// to twenty-five, and keep anyone from flooding its inbox.
  static RateLimit emailCodeTarget(String role) => RateLimit(
    key: 'auth:$role:email-code:target',
    limit: 5,
    window: const Duration(hours: 1),
    penalty: const Duration(hours: 1),
    maxPenalty: const Duration(hours: 6),
    failOpen: false,
  );

  /// SMS codes asked from one address, an SMS costing money: five an hour.
  static RateLimit phoneCodeCaller(String role) => RateLimit(
    key: 'auth:$role:phone-code:caller',
    limit: 5,
    window: const Duration(hours: 1),
    penalty: const Duration(hours: 1),
    failOpen: false,
  );

  /// SMS codes sent to one number, keyed on its digest: three a quarter of
  /// an hour, so that nobody floods a phone or runs up a bill on one
  /// number.
  static RateLimit phoneCodeTarget(String role) => RateLimit(
    key: 'auth:$role:phone-code:target',
    limit: 3,
    window: const Duration(minutes: 15),
    penalty: const Duration(hours: 1),
    failOpen: false,
  );

  /// Every SMS of one role in an hour, all numbers and addresses together,
  /// [perHour] at most: the last guard against a fraud that rotates both.
  static RateLimit smsBudget(String role, int perHour) => RateLimit(
    key: 'auth:$role:sms:budget',
    limit: perHour,
    window: const Duration(hours: 1),
    maxPenalty: const Duration(minutes: 15),
    failOpen: false,
  );

  /// The one bucket of [smsBudget], which every SMS of the role shares.
  static const String everyone = 'role';

  /// Changes of the email or the phone asked for one account, keyed on the
  /// account: three an hour, so a session cannot send codes to addresses in
  /// a loop.
  static RateLimit contactChange(String role) => RateLimit(
    key: 'auth:$role:contact-change:target',
    limit: 3,
    window: const Duration(hours: 1),
    penalty: const Duration(hours: 1),
    maxPenalty: const Duration(hours: 6),
    failOpen: false,
  );

  /// Wrong second factors given for one account, keyed on the account: a
  /// code of six digits accepted over three steps leaves three chances in a
  /// million per guess, and five guesses a quarter of an hour keep it that
  /// way for whoever stole the password.
  static RateLimit secondFactor(String role) => RateLimit(
    key: 'auth:$role:second-factor:target',
    limit: 5,
    window: const Duration(minutes: 15),
    penalty: const Duration(minutes: 15),
    maxPenalty: const Duration(hours: 1),
    failOpen: false,
  );

  /// Passkeys started for one account, keyed on the account: ten an hour.
  static RateLimit passkeyRegistration(String role) => RateLimit(
    key: 'auth:$role:passkey:target',
    limit: 10,
    window: const Duration(hours: 1),
    penalty: const Duration(hours: 1),
    maxPenalty: const Duration(hours: 6),
    failOpen: false,
  );

  /// Password reset requests from one address.
  static RateLimit resetCaller(String role) => RateLimit(
    key: 'auth:$role:reset:caller',
    limit: 5,
    window: const Duration(minutes: 15),
    penalty: const Duration(minutes: 15),
    maxPenalty: const Duration(hours: 1),
    failOpen: false,
  );

  /// Password reset requests for one address.
  static RateLimit resetTarget(String role) => RateLimit(
    key: 'auth:$role:reset:target',
    limit: 3,
    window: const Duration(minutes: 15),
    penalty: const Duration(minutes: 15),
    maxPenalty: const Duration(minutes: 15),
    failOpen: false,
  );

  /// The decision of the first of [limits] that refuses its bucket, or null
  /// when every one lets the call through.
  ///
  /// Each limit counts the call, in order, and the ones after a refusal
  /// count nothing, so a call refused by its caller's limit does not spend
  /// the budget of the person it aims at.
  ///
  /// ```dart
  /// final limited = await AuthLimits.firstLimited([
  ///   (AuthLimits.signUpCaller('user'), AuthLimits.callerBucket()),
  ///   (AuthLimits.signUpTarget('user'), AuthLimits.targetBucket(email)),
  /// ]);
  /// ```
  static Future<Limited?> firstLimited(
    List<(RateLimit, String)> limits,
  ) async {
    for (final (limit, bucket) in limits) {
      if (await RateLimiter.port(limit, bucket) case final Limited limited) {
        return limited;
      }
    }
    return null;
  }

  /// The bucket of the caller of the request in progress.
  static String callerBucket() => RateBucket.address(RequestScope.current?.ip);

  /// The bucket of the account an address names, by its digest, so that
  /// the address never appears in Valkey.
  static String targetBucket(String email) => 'target:${sha256Hex(email)}';

  /// The bucket of the account [accountId], for the limits counted once
  /// the account is known.
  static String accountBucket(String accountId) => 'account:$accountId';
}
