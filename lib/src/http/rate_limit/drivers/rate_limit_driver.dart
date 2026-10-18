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

import 'dart:async';

import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limit.dart';

/// Where a rate limiter counts: Valkey, the memory of this instance, or a
/// plain count for a test.
///
/// `RateLimiter` fills its three ports from one driver, so the port that
/// counts, the port that peeks and the port that gives a call back always
/// read the same counts: a test that counts in memory never peeks at
/// Valkey. The three drivers, `ValkeyRateLimiter`, `LocalRateLimiter` and
/// `MemoryRateLimiter`, answer the same three calls, and a driver is chosen
/// once, never per call.
///
/// ```dart
/// final RateLimitDriver driver = MemoryRateLimiter();
/// await driver.hit(limit, 'ip:203.0.113.7'); // Allowed(limit.limit - 1)
/// await driver.peek(limit, 'ip:203.0.113.7'); // Allowed(limit.limit - 1)
/// await driver.refund(limit, 'ip:203.0.113.7');
/// await driver.peek(limit, 'ip:203.0.113.7'); // Allowed(limit.limit)
/// ```
abstract interface class RateLimitDriver {
  /// Counts one call of [bucket] against [limit], and says whether it
  /// passes.
  FutureOr<RateDecision> hit(RateLimit limit, String bucket);

  /// The decision the next call of [bucket] under [limit] would meet,
  /// without counting it.
  FutureOr<RateDecision> peek(RateLimit limit, String bucket);

  /// Gives back one call that [hit] let through on [bucket] under [limit],
  /// once what it counted turned out not to be what the limit bounds.
  ///
  /// A limit that bounds failures only counts each attempt before checking
  /// it, so that attempts sent at once are all counted, and gives the call
  /// back when the attempt succeeds. A bucket never counted, or blocked,
  /// is left as it is: a refund never lifts a block.
  FutureOr<void> refund(RateLimit limit, String bucket);
}
