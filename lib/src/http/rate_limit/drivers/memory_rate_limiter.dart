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

import 'package:scribe/src/http/rate_limit/drivers/rate_limit_driver.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limit.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';

/// A rate limiter that counts calls in memory and never refills, for tests.
///
/// The limiter of the server is `ValkeyRateLimiter`, on Valkey, with a
/// window that refills; this one only lets a test check that a route counts
/// its calls and answers `429`. A call past the limit is answered [Limited]
/// for the penalty of the limit, and every later call too.
///
/// ```dart
/// final limiter = MemoryRateLimiter();
/// RateLimiter.port = limiter.hit;
/// RateLimiter.peekPort = limiter.peek;
/// RateLimiter.refundPort = limiter.refund;
/// ```
final class MemoryRateLimiter implements RateLimitDriver {
  /// The calls counted so far, by `<limit key>:<bucket>`.
  final Map<String, int> _counts = {};

  /// The calls counted so far, by `<limit key>:<bucket>`.
  Map<String, int> get counts => Map.unmodifiable(_counts);

  /// Counts one call of [bucket] against [limit]; use as a [RateLimiterPort].
  @override
  Future<RateDecision> hit(RateLimit limit, String bucket) async {
    final key = '${limit.key}:$bucket';
    final count = (_counts[key] ?? 0) + 1;
    _counts[key] = count;
    return count <= limit.limit
        ? Allowed(limit.limit - count)
        : Limited(limit.penalty);
  }

  /// The decision the next [hit] of [bucket] under [limit] would meet,
  /// without counting it; use as `RateLimiter.peekPort`.
  ///
  /// ```dart
  /// await limiter.hit(limit, 'ip:1.2.3.4');
  /// await limiter.peek(limit, 'ip:1.2.3.4'); // Allowed(limit.limit - 1)
  /// ```
  @override
  Future<RateDecision> peek(RateLimit limit, String bucket) async {
    final count = _counts['${limit.key}:$bucket'] ?? 0;
    return count < limit.limit
        ? Allowed(limit.limit - count)
        : Limited(limit.penalty);
  }

  /// Gives back one call counted on [bucket] under [limit]; use as
  /// `RateLimiter.refundPort`.
  ///
  /// ```dart
  /// await limiter.hit(limit, 'ip:1.2.3.4');
  /// await limiter.refund(limit, 'ip:1.2.3.4');
  /// limiter.counts; // {}
  /// ```
  @override
  Future<void> refund(RateLimit limit, String bucket) async {
    final key = '${limit.key}:$bucket';
    final count = _counts[key];
    if (count == null || count > limit.limit) return;
    if (count <= 1) {
      _counts.remove(key);
    } else {
      _counts[key] = count - 1;
    }
  }
}
