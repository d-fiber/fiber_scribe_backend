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

import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/cron_keys.dart';
import 'package:scribe/src/capabilities/shared/failure_log.dart';
import 'package:scribe/src/capabilities/storage/cache/distributed_lock.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The logger of the crons, whose lines carry the scope `cron`.
const Logger _log = Logger('cron');

/// The lock that keeps two tries of a cron from running at once across the
/// fleet, `cron:running:<name>`, held for a [lease] renewed while the work
/// runs.
///
/// An occurrence that runs longer than its period would otherwise start the
/// next occurrence beside it, on another instance. This lock refuses that next
/// try until the work of the current one really ends, even past its timeout:
/// Dart cannot cancel the work, so a timeout only tells the try as failed.
///
/// The lock is held for two minutes from its last renewal, and the loop renews
/// it at each wake while the work runs. An instance that dies frees it within
/// two minutes rather than after the timeout of the cron, which can be hours,
/// and an instance that lives keeps it as long as its work runs. It is
/// released when the work ends.
///
/// ```dart
/// final lease = RunningLease(attempt);
/// if (!await lease.claim()) return; // the previous try still runs
/// try {
///   await work();                    // the loop calls lease.renewIfDue(now)
/// } finally {
///   await lease.release();
/// }
/// ```
final class RunningLease {
  /// The lease of the cron [attempt] tries.
  RunningLease(CronTry attempt)
    : _attempt = attempt,
      _lock = DistributedLock(CronKeys(attempt.cron.name).running, hold: lease);

  /// How long the lease outlives its last renewal, two minutes, whatever the
  /// timeout of the cron.
  ///
  /// The loop wakes at least every thirty seconds and renews then, so the lease
  /// survives three wakes without a renewal before another instance may take
  /// it. A hold cut down to a shorter timeout could lapse between two wakes
  /// while the work runs past that timeout.
  static const Duration lease = Duration(minutes: 2);

  /// How long after its last renewal the lease is renewed, twenty seconds.
  static const Duration renewEvery = Duration(seconds: 20);

  /// The try holding the lease, named in the log.
  final CronTry _attempt;

  /// The lock in Valkey, under the key of the cron.
  final DistributedLock _lock;

  /// When the lease was taken or last renewed.
  DateTime _renewedAt = DateTime.utc(0);

  /// Takes the lease, and answers whether no other try held it.
  ///
  /// Throws what the cache store throws when Valkey does not answer.
  Future<bool> claim() async {
    final claimed = await _lock.claim();
    if (claimed) _renewedAt = Clock.now();
    return claimed;
  }

  /// Renews the lease when its last renewal is [renewEvery] old at [now].
  ///
  /// It does not wait for the store: a renewal refused, because the lease ran
  /// out meanwhile and another try may start, is logged as a warning, and one
  /// that fails, whatever it throws, through [FailureLog.failure].
  void renewIfDue(DateTime now) {
    if (now.difference(_renewedAt) < renewEvery) return;
    _renewedAt = now;
    unawaited(
      _lock.extend().then(
        (held) {
          if (!held) {
            _log.warning(
              'running lock lost, another occurrence may start',
              fields: _attempt.fields,
            );
          }
        },
        onError: (Object error, StackTrace stackTrace) => _log.failure(
          'running lock not renewed, it expires on its own',
          _attempt.fields,
          error,
          stackTrace,
        ),
      ),
    );
  }

  /// Gives the lease back, or logs that it expires on its own when the store
  /// fails; it never throws, since it runs in the `finally` of a try.
  Future<void> release() async {
    try {
      await _lock.release();
    } on Object catch (error, stackTrace) {
      _log.failure(
        'running lock not released, it expires on its own',
        _attempt.fields,
        error,
        stackTrace,
      );
    }
  }
}
