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

import 'package:scribe/src/http/rate_limit/rate_bucket.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limit.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';

/// The quota of failed proofs of one address, which every check of a proof
/// reads before it and charges when it fails.
///
/// Without it, a request with a forged token, a wrong internal secret or a
/// bad webhook signature is answered `401` as often as it comes, so
/// guessing costs nothing but bandwidth. A failed proof is charged with
/// [charge] to `unproven:<address>`, an IPv6 address by its `/64`, and
/// [blockOf] peeks at the address before the next proof runs: once its
/// quota is spent, the request is answered `429` with `Retry-After` before
/// any token, secret or signature it carries is checked. A proven caller
/// never spends it, and a route open to anonymous callers never asks.
///
/// The peek comes before the proof, so a spent address is refused for
/// everyone behind it, valid tokens included, until its block ends. That
/// is what keeps a guess that happens to be right from being told so; it
/// is also why the block is short and capped, since an office or a school
/// shares one address.
///
/// The limit fails closed: while Valkey cannot be reached, every proof is
/// refused with `503` and `Retry-After` of [RateLimit.penalty], a valid
/// one too, and a route open to anyone keeps serving. The `503` rather
/// than a `429` tells the client, and the metrics, that the server cannot
/// count, not that the address guessed too often. Counting on each
/// instance, as a limit that fails open does, would give a guesser the
/// quota of every instance, and of every isolate of each, at once, so the
/// outage of Valkey would be the moment to guess; a short refusal of the
/// callers who prove themselves is the price, paid only while Valkey is
/// out.
///
/// The authentication middlewares and `Endpoints` share it, so a failed
/// token and a failed secret count against the same address.
///
/// ```dart
/// final block = await UnprovenQuota.blockOf(scope.ip); // null, or Limited
/// if (!proven) await UnprovenQuota.charge(scope.ip);
/// ```
abstract final class UnprovenQuota {
  /// The limit on failed proofs: 20 a minute, then a block of one minute
  /// that doubles at each repeat within an hour, up to fifteen minutes,
  /// and a refusal of one minute while Valkey cannot be reached.
  static const RateLimit limit = RateLimit(
    key: 'unproven',
    limit: 20,
    window: Duration(minutes: 1),
    maxPenalty: Duration(minutes: 15),
    strikeMemory: Duration(hours: 1),
    failOpen: false,
  );

  /// The refusal that keeps a proof of [ip] from being checked, with how
  /// long to wait, or null while it is under [limit], asked without
  /// counting anything.
  ///
  /// The refusal is [Limited.unavailable] while Valkey cannot count. It
  /// costs one call to the limiter, so it is asked only where a proof can
  /// fail.
  static Future<Limited?> blockOf(String? ip) async {
    final decision = await RateLimiter.peekPort(limit, RateBucket.address(ip));
    return decision is Limited ? decision : null;
  }

  /// The refusal that keeps a proof of [ip] from being checked, or null
  /// once that proof is counted against [limit] ahead of its check.
  ///
  /// [blockOf] reads the quota and [charge] counts after the check, so a
  /// burst of proofs sent at once is checked in full before the first
  /// failure counts. That is harmless for a token, a secret or a signature,
  /// which no burst guesses, but not for a password a person chose: a
  /// password is counted here first, and [release] gives the count back
  /// once it holds. A proof that fails keeps its count, so it needs no
  /// [charge].
  ///
  /// ```dart
  /// if (await UnprovenQuota.reserve(scope.ip) case final block?) refuse(block);
  /// if (proven) await UnprovenQuota.release(scope.ip);
  /// ```
  static Future<Limited?> reserve(String? ip) async {
    final decision = await RateLimiter.port(limit, RateBucket.address(ip));
    return decision is Limited ? decision : null;
  }

  /// Gives back the proof of [ip] that [reserve] counted, once it held.
  static Future<void> release(String? ip) =>
      RateLimiter.refundPort(limit, RateBucket.address(ip));

  /// Charges one failed proof to [ip], against [limit].
  ///
  /// The decision is not read: the request is already refused, and the
  /// next one from the address is answered by [blockOf].
  static Future<void> charge(String? ip) async {
    await RateLimiter.port(limit, RateBucket.address(ip));
  }
}
