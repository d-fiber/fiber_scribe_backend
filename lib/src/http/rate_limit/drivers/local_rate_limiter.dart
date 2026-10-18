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

import 'dart:collection';
import 'dart:math' as math;

import 'package:scribe/src/http/rate_limit/drivers/rate_limit_driver.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limit.dart';

/// The limits counted in the memory of this instance, while Valkey cannot
/// be reached.
///
/// It runs the algorithm of the Valkey script, on a monotonic clock: a burst
/// of [RateLimit.limit] calls refilled over the window, and a block that
/// doubles at each repeat offence. Each instance counts on its own, so the
/// limit a caller meets is multiplied by the number of instances, which is
/// still a limit where letting every call through would be none.
///
/// Each limit counts its buckets apart, as on Valkey: a caller who spends
/// the quota of one route keeps the quota of the others.
///
/// It remembers at most [capacity] buckets, the least recently used going
/// first, so a flood of distinct callers during an outage cannot grow it.
final class LocalRateLimiter implements RateLimitDriver {
  /// The most buckets remembered at once.
  static const int capacity = 10000;

  /// The monotonic clock every bucket is read on, started with this limiter.
  final Stopwatch _clock = Stopwatch()..start();

  /// The buckets counted so far, the least recently used first.
  final LinkedHashMap<String, _LocalBucket> _buckets = LinkedHashMap();

  /// Counts one call of [bucket] against [limit], at once.
  @override
  RateDecision hit(RateLimit limit, String bucket) {
    final now = _now;
    final counted = _take(_keyOf(limit, bucket));
    if (counted.blockedUntil > now) {
      return Limited(_duration(counted.blockedUntil - now));
    }
    if (counted.forgottenAt <= now) counted.strikes = 0;
    final window = limit.window.inMicroseconds.toDouble();
    final interval = window / limit.limit;
    final next = math.max(counted.arrival, now) + interval;
    if (next - now <= window + _slack) {
      counted.arrival = next;
      return Allowed(((window - (next - now) + _slack) / interval).floor());
    }
    counted
      ..strikes += 1
      ..arrival = 0
      ..forgottenAt = now + limit.strikeMemory.inMicroseconds;
    final penalty = math
        .min(
          limit.penalty.inMicroseconds * math.pow(2, counted.strikes - 1),
          limit.maxPenalty.inMicroseconds,
        )
        .toDouble();
    counted.blockedUntil = now + penalty;
    return Limited(_duration(penalty));
  }

  /// The decision the next call of [bucket] under [limit] would meet,
  /// without counting it.
  ///
  /// A bucket never counted is [Allowed] its whole [RateLimit.limit].
  @override
  RateDecision peek(RateLimit limit, String bucket) {
    final now = _now;
    final counted = _buckets[_keyOf(limit, bucket)];
    if (counted == null) return Allowed(limit.limit);
    if (counted.blockedUntil > now) {
      return Limited(_duration(counted.blockedUntil - now));
    }
    final window = limit.window.inMicroseconds.toDouble();
    final interval = window / limit.limit;
    final arrival = math.max(counted.arrival, now);
    if (arrival + interval - now <= window + _slack) {
      return Allowed(((window - (arrival - now) + _slack) / interval).floor());
    }
    return Limited(_duration(arrival + interval - now - window));
  }

  /// Gives back one call counted on [bucket] under [limit], one emission
  /// interval taken off its arrival time.
  @override
  void refund(RateLimit limit, String bucket) {
    final counted = _buckets[_keyOf(limit, bucket)];
    if (counted == null || counted.blockedUntil > _now) return;
    counted.arrival -= limit.window.inMicroseconds / limit.limit;
  }

  /// Forgets every bucket, once Valkey counts again.
  void clear() => _buckets.clear();

  /// A microsecond, the rounding of an interval that is rarely whole.
  static const double _slack = 1;

  /// The current time, in microseconds on [_clock].
  double get _now => _clock.elapsedMicroseconds.toDouble();

  /// The key [bucket] is counted under for [limit]: the key of the limit,
  /// then the bucket, as `ValkeyRateLimiter` and `MemoryRateLimiter` count
  /// it.
  static String _keyOf(RateLimit limit, String bucket) =>
      '${limit.key}:$bucket';

  /// The bucket [key], made the most recently used, and created if new.
  _LocalBucket _take(String key) {
    final bucket = _buckets.remove(key) ?? _LocalBucket();
    if (_buckets.length >= capacity) _buckets.remove(_buckets.keys.first);
    _buckets[key] = bucket;
    return bucket;
  }

  /// The duration of [microseconds], rounded up to the next microsecond.
  static Duration _duration(double microseconds) =>
      Duration(microseconds: microseconds.ceil());
}

/// The state of one bucket, in microseconds on the clock of its limiter.
final class _LocalBucket {
  /// The theoretical arrival time of the next call.
  double arrival = 0;

  /// The end of the block, in the past when the bucket is not blocked.
  double blockedUntil = 0;

  /// The offences still remembered.
  int strikes = 0;

  /// When [strikes] are forgotten.
  double forgottenAt = 0;
}
