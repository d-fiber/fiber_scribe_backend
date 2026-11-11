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

import 'dart:math';

import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limit.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';

/// How many jobs of a queue may run per window across the fleet, and in
/// which bucket each job counts.
///
/// A handler that calls a provider allowed a hundred calls a minute
/// must not make a hundred and one, whatever the number of instances; a
/// count per instance would be multiplied by the fleet.
///
/// [limit] is counted in Valkey through `RateLimiter.port`, in the
/// bucket [by] names for a job, or `all`. [waitFor] answers `null` for a
/// job that may run, and otherwise the wait until the limit comes back,
/// plus a random half of it so that the jobs refused together do not all
/// come back together.
///
/// `QueueClient.rateLimit` builds it, and the consumer asks it before each
/// job.
///
/// ```dart
/// final wait = await rateLimit.waitFor(sms);
/// if (wait != null) park(sms, wait);
/// ```
final class JobRateLimit<T> {
  /// A limit of [limit], counted per bucket [by] names, or in one bucket.
  JobRateLimit(this.limit, this.by);

  /// The source of the random half added to each wait.
  static final Random _random = Random();

  /// The limit, keyed `queue:<name>`, whose penalty is one window and never
  /// doubles, so that the average stays under the limit.
  final RateLimit limit;

  /// The bucket of a job, or `null` for one bucket for the whole queue.
  final String Function(T job)? by;

  /// Whether every job of the queue counts in one bucket, so that a job
  /// held back means that every other one would be as well.
  bool get sharesOneBucket => by == null;

  /// The wait before [job] may run, or `null` when it may run now.
  Future<Duration?> waitFor(T job) async {
    final decision = await RateLimiter.port(limit, by?.call(job) ?? 'all');
    return switch (decision) {
      Allowed() => null,
      Limited(:final retryAfter) =>
        retryAfter +
            Duration(
              milliseconds: _random.nextInt(
                retryAfter.inMilliseconds ~/ 2 + 1,
              ),
            ),
    };
  }
}
