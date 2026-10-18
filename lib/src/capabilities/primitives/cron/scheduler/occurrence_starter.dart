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

import 'package:scribe/src/capabilities/primitives/cron/cron_event.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/cron_news.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/cron_observer.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/scheduler/occurrence_lock.dart';
import 'package:scribe/src/capabilities/primitives/cron/scheduler/scheduled_cron.dart';
import 'package:scribe/src/capabilities/primitives/cron/scheduler/try_runner.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/state_store.dart';

/// The step between a due occurrence and its try: it starts the try only
/// once the fleet gives the occurrence to this instance.
///
/// Every instance reaches the same occurrence at the same moment. Before a
/// try runs, three answers are needed, each from its own place: whether the
/// previous try still runs here, whether this instance took the lock of the
/// occurrence first, and whether the cron is paused across the fleet. Kept
/// apart from the loop, which only decides when, the order of those
/// questions reads in one place. The pause comes after the lock, so that it
/// is read by the one instance that won the occurrence rather than by every
/// isolate of the fleet, and a paused occurrence is told skipped once.
///
/// [fire] asks the three for an occurrence, and [retry] only the pause for
/// a retry, whose occurrence this instance already holds. A skip is told to
/// the observer; a lock that fails, whatever Valkey throws, skips the
/// occurrence rather than stopping the loop.
///
/// `Scheduler` builds one around its runner and calls it at each tick.
///
/// ```dart
/// final starter = OccurrenceStarter(runner, observer);
/// await starter.fire(scheduled, CronTry(cron, occurrence));
/// ```
final class OccurrenceStarter {
  /// A starter handing its tries to [_runner] and telling its skips to
  /// [_observer].
  const OccurrenceStarter(this._runner, this._observer);

  /// The runner of the tries this starter lets through.
  final TryRunner _runner;

  /// The observer told of each skip.
  final CronObserver _observer;

  /// Starts the occurrence [attempt] tries, once the fleet gives it to this
  /// instance.
  ///
  /// It skips the occurrence when the previous try still runs here, leaves
  /// it when another instance took its lock first, and skips it when the
  /// cron is paused; a lock that fails, whatever Valkey throws, skips it,
  /// logged, rather than stopping the loop.
  Future<void> fire(ScheduledCron scheduled, CronTry attempt) async {
    if (scheduled.isRunning) {
      return _observer.hear(TrySkipped(attempt, CronSkip.runningHere));
    }
    try {
      if (!await OccurrenceLock(attempt).claim()) return;
    } on Object catch (error, stackTrace) {
      return _observer.hear(
        TrySkipped(
          attempt,
          CronSkip.lockFailed,
          error: error,
          stackTrace: stackTrace,
        ),
      );
    }
    if (await _isPaused(attempt)) return;
    await _runner.run(scheduled, attempt);
  }

  /// Runs the retry [attempt], unless its cron was paused since the failure.
  Future<void> retry(ScheduledCron scheduled, CronTry attempt) async {
    if (await _isPaused(attempt)) return;
    await _runner.run(scheduled, attempt);
  }

  /// Whether the cron of [attempt] is paused, or its pause cannot be read,
  /// either of which skips it.
  ///
  /// A pause is how a person stops a cron that misbehaves, so a store that
  /// cannot answer, whatever it throws, skips the occurrence as
  /// `CronSkip.pauseUnread`, logged with the error, rather than run it
  /// against a pause nobody could check. The pause and the locks may live
  /// in two stores, Postgres and Valkey, so the lock that comes next cannot
  /// be counted on to fail as well.
  Future<bool> _isPaused(CronTry attempt) async {
    try {
      if (!await StateStore.current.isPaused(attempt.cron.name)) return false;
    } on Object catch (error, stackTrace) {
      await _observer.hear(
        TrySkipped(
          attempt,
          CronSkip.pauseUnread,
          error: error,
          stackTrace: stackTrace,
        ),
      );
      return true;
    }
    await _observer.hear(TrySkipped(attempt, CronSkip.paused));
    return true;
  }
}
