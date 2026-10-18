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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/primitives/cron/cron_client.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/scheduler/running_lease.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/cron_state.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/stored_state.dart';

/// A cron as one instance schedules it: its next occurrence, the retry it owes,
/// and the lease of the try it runs.
///
/// A [CronClient] is a declaration, the same object everywhere and sealed once open.
/// What changes while the loop runs, the next occurrence, the retry planned
/// after a failure, the try running here, belongs to the instance, and lives
/// here.
///
/// It answers the questions of the loop: when to wake ([wake]), which
/// occurrence is due ([takeDue]), which retry is due ([takeRetry]), whether a
/// try runs here ([isRunning]), and the state of the cron with its delay
/// ([stateFrom]).
///
/// `Scheduler` builds one per cron, and asks it at each wake.
///
/// ```dart
/// final scheduled = ScheduledCron(sweep, Clock.now());
/// if (scheduled.takeDue(Clock.now()) case final occurrence?) {
///   await runner.run(scheduled, CronTry(sweep, occurrence));
/// }
/// ```
final class ScheduledCron {
  /// [cron], scheduled from [now], or from the start of its catch-up window
  /// before [now] when it has one, and sealed.
  ///
  /// With a window, the first occurrence may be in the past: [takeDue] answers
  /// it at the first tick, and its lock tells whether another instance already
  /// ran it.
  ScheduledCron(this.cron, DateTime now) {
    cron.seal();
    _moveTo(cron.scheduled.next(now.subtract(cron.catchUpWindow)));
  }

  /// How long after it should have started an occurrence with no try recorded
  /// counts as overdue: two minutes, four wakes of the loop.
  static const Duration lateAfter = Duration(minutes: 2);

  /// The cron scheduled.
  final CronClient cron;

  /// The lease of the try running here, null when none runs; the loop renews
  /// it.
  RunningLease? lease;

  /// The retry this instance owes after a failure, null when it owes none.
  PendingRetry? retry;

  /// The next occurrence, before any jitter.
  late DateTime _next;

  /// The instant [_next] starts at, after its jitter.
  late DateTime _start;

  /// The next occurrence, in UTC, before any jitter.
  DateTime get next => _next;

  /// Whether a try of this cron runs on this instance.
  bool get isRunning => lease != null;

  /// The earliest instant this cron needs the loop: its next start, or its
  /// retry when that comes first.
  DateTime get wake {
    final at = retry?.at;
    return at != null && at.isBefore(_start) ? at : _start;
  }

  /// The latest occurrence started by [now], moving past it, or null when none
  /// is.
  ///
  /// Only the latest starts: those missed while nothing ran are skipped, not
  /// caught up, and the one started is the one the rest of the fleet starts
  /// too.
  ///
  /// ```dart
  /// // every minute, loop asleep from 09:01 to 09:03:10
  /// scheduled.takeDue(DateTime.utc(2026, 10, 1, 9, 3, 10)); // 09:03, not 09:01
  /// scheduled.takeDue(DateTime.utc(2026, 10, 1, 9, 3, 20)); // null
  /// ```
  DateTime? takeDue(DateTime now) {
    if (_start.isAfter(now)) return null;
    var occurrence = _next;
    for (
      var later = cron.scheduled.next(occurrence);
      !cron.startOf(later).isAfter(now);
      later = cron.scheduled.next(later)
    ) {
      occurrence = later;
    }
    _moveTo(cron.scheduled.next(occurrence));
    return occurrence;
  }

  /// The retry due by [now], taken off this cron, or null.
  PendingRetry? takeRetry(DateTime now) {
    final due = retry;
    if (due == null || due.at.isAfter(now)) return null;
    retry = null;
    return due;
  }

  /// The state of this cron from what the store holds, as of [now].
  ///
  /// It is overdue when the occurrence after the last try recorded should have
  /// started more than [lateAfter] ago, unless it is paused or no try is
  /// recorded.
  CronState stateFrom(StoredState stored, DateTime now) {
    final last = stored.lastOccurrence;
    return stored.stateOf(
      name: cron.name,
      next: _next,
      overdue:
          !stored.paused &&
          last != null &&
          cron.startOf(cron.scheduled.next(last)).add(lateAfter).isBefore(now),
    );
  }

  /// Makes [occurrence] the next one, and computes when it starts.
  void _moveTo(DateTime occurrence) {
    _next = occurrence;
    _start = cron.startOf(occurrence);
  }
}

/// The next try of a failed occurrence, and when it starts.
///
/// It lives in memory, on the instance that ran the failed try: an instance
/// that stops loses it, which is why work that must never be lost belongs to a
/// queue.
@immutable
final class PendingRetry {
  /// The try [attempt], starting at [at].
  const PendingRetry(this.attempt, this.at);

  /// The try owed, of the same occurrence, numbered one more.
  final CronTry attempt;

  /// When it starts.
  final DateTime at;

  /// Whether the next occurrence has started by [now], which drops this retry:
  /// it would run beside that occurrence, which does the work anyway.
  bool isOvertakenAt(DateTime now) =>
      !attempt.cron.scheduled.next(attempt.occurrence).isAfter(now);
}
