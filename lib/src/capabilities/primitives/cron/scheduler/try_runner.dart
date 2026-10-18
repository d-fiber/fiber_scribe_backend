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

import 'package:scribe/src/capabilities/primitives/cron/cron_event.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/cron_news.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/cron_observer.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/cron_run.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/outcome.dart';
import 'package:scribe/src/capabilities/primitives/cron/scheduler/running_lease.dart';
import 'package:scribe/src/capabilities/primitives/cron/scheduler/scheduled_cron.dart';
import 'package:scribe/src/capabilities/primitives/cron/scheduler/slots.dart';
import 'package:scribe/src/capabilities/shared/in_flight.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/scope/system.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The logger of the crons, whose lines carry the scope `cron`.
const Logger _log = Logger('cron');

/// The runner of the tries of the crons on one instance: each under the running
/// lease and a slot, within its timeout, told to the observer, with its retry
/// planned when it throws.
///
/// Running one try touches the lease, the slots, the timeout, the
/// cancellation, the retry and the observers. Kept apart from the loop, which
/// only decides when, each stays readable, and a try runs the same way whether
/// the loop, a retry or `CronCapability.trigger` starts it.
///
/// A try is skipped when a previous one runs here, or elsewhere, which the
/// lease tells. Otherwise it takes a slot, waiting for one when the instance is
/// full, tells the observer it started, and runs the work. When the work ends
/// within its timeout, a failure with a retry left plans that retry, and the
/// observer hears how it ended. When the timeout passes first, the work is
/// asked to stop and the try is told as timed out right away, but the lease
/// and the slot stay taken until the work really ends: Dart cannot cancel a
/// future, and giving them back earlier would let the next occurrence, here
/// or on another instance, run beside work that is still going.
///
/// The observers are waited for [observerLimit] at most each time, a
/// callback of the project among them: the lease is renewed for as long as
/// the try holds it, so a callback that never returns would otherwise keep
/// the cron from running again anywhere in the fleet. Past the limit, the
/// observers go on without being waited for, with a warning.
///
/// `Scheduler` builds one and calls [run]; a project never does.
///
/// ```dart
/// final runner = TryRunner(concurrency: 20, observer: const LogObserver());
/// final ran = await runner.run(scheduled, CronTry(cron, occurrence));
/// ```
final class TryRunner {
  /// A runner of at most [concurrency] tries at once, telling [observer]
  /// and waiting for it [observerLimit] at most.
  TryRunner({
    required int concurrency,
    required CronObserver observer,
    this.observerLimit = defaultObserverLimit,
  }) : _slots = Slots(concurrency),
       _observer = observer;

  /// The [observerLimit] of the runner `Scheduler` builds, thirty seconds:
  /// enough for the state to be written and a callback to send an alert,
  /// short against the minute of a running lease.
  static const Duration defaultObserverLimit = Duration(seconds: 30);

  /// The longest a try waits for its observers each time it tells them
  /// something, after which they go on without being waited for.
  final Duration observerLimit;

  /// How long work may go on past its timeout before its end is logged as a
  /// warning, five seconds.
  ///
  /// Work that reads the cancellation ends a moment after its timeout and logs
  /// nothing more. Work that ends later held its lease and its slot all that
  /// time, and the warning names the cron and the overrun.
  static const Duration overrunAllowance = Duration(seconds: 5);

  /// The places of this instance, shared by every cron.
  final Slots _slots;

  /// The observer told how each try goes.
  final CronObserver _observer;

  /// The work running, past its timeout or not, which [stop] asks to stop.
  final Set<CronRun> _runs = {};

  /// The waits for work past its timeout, which [overruns] hands out.
  final InFlight _overruns = InFlight();

  /// Whether the loop is stopping, which plans no more retries.
  bool _stopping = false;

  /// The work past its timeout and still running, each future completing once
  /// the work ends and its slot and lease are given back; none throws.
  ///
  /// `Scheduler.stop` waits for them within its grace.
  Iterable<Future<void>> get overruns => _overruns.futures;

  /// Runs [attempt] of [scheduled], and answers once it ends or times out
  /// whether its work ran: it does not while a previous try runs, here or
  /// elsewhere, or when the running lease cannot be read, whatever Valkey
  /// throws.
  ///
  /// It never throws: the work, the observer and the lease each catch what
  /// they throw. The slot and the lease are given back when the work ends,
  /// which for work past its timeout comes after this future completes; until
  /// then the loop renews the lease like that of any running try, and the
  /// occurrences of the cron are skipped, here and elsewhere.
  ///
  /// A try that times out is told as such at its timeout and never retried:
  /// its failure is already final for the observers, the state and the callbacks,
  /// and a retry could only start once the work ends, which it may never do.
  Future<bool> run(ScheduledCron scheduled, CronTry attempt) async {
    if (scheduled.isRunning) {
      await _tell(TrySkipped(attempt, CronSkip.runningHere));
      return false;
    }
    final lease = RunningLease(attempt);
    try {
      if (!await lease.claim()) {
        await _tell(TrySkipped(attempt, CronSkip.runningElsewhere));
        return false;
      }
    } on Object catch (error, stackTrace) {
      await _tell(
        TrySkipped(
          attempt,
          CronSkip.lockFailed,
          error: error,
          stackTrace: stackTrace,
        ),
      );
      return false;
    }
    scheduled.lease = lease;
    await _slots.take();
    final run = CronRun(
      system: System.trusted('cron:${attempt.cron.name}'),
      occurrence: attempt.occurrence,
      attempt: attempt.number,
    );
    _runs.add(run);
    (Future<Outcome>, DateTime)? overrun;
    try {
      final startedAt = Clock.now();
      await _tell(TryStarted(attempt, startedAt));
      final ended = _work(attempt, run, startedAt);
      final outcome = await ended.timeout(
        attempt.cron.timeLimit,
        onTimeout: () => TimedOut(startedAt, Clock.now()),
      );
      if (outcome is TimedOut) {
        run.cancel();
        overrun = (ended, outcome.endedAt);
      }
      await _report(scheduled, attempt, outcome);
    } finally {
      if (overrun case (final ended, final timedOutAt)) {
        _holdUntil(ended, timedOutAt, scheduled, attempt, run, lease);
      } else {
        await _free(scheduled, run, lease);
      }
    }
    return true;
  }

  /// Tells [news] to the observer, waiting for it [observerLimit] at most,
  /// then logs a warning and leaves it running; it never throws, since
  /// each observer catches what it throws.
  Future<void> _tell(CronNews news) => _observer
      .hear(news)
      .timeout(
        observerLimit,
        onTimeout: () => _log.warning(
          'cron observers still running, no longer waited for',
          fields: {
            ...news.attempt.fields,
            'limit_ms': observerLimit.inMilliseconds,
          },
        ),
      );

  /// Asks the work running to stop, and plans no retry from now on.
  ///
  /// `Scheduler.stop` calls it on `SIGTERM`.
  void stop() {
    _stopping = true;
    for (final run in _runs.toList()) {
      run.cancel();
    }
  }

  /// The end of the work of [attempt], given [run] and started at
  /// [startedAt]; it never throws.
  ///
  /// A `TimeoutException` the work throws itself is a [Failed] like any other;
  /// only the timeout of the try, which [run] waits for on top of this future,
  /// is a [TimedOut].
  Future<Outcome> _work(CronTry attempt, CronRun run, DateTime startedAt) =>
      Future.sync(() => attempt.cron.work(run)).then<Outcome>(
        (_) => Succeeded(startedAt, Clock.now()),
        onError: (Object error, StackTrace stackTrace) =>
            Failed(startedAt, Clock.now(), error, stackTrace),
      );

  /// Keeps the slot and [lease] of [attempt] taken until [ended] completes,
  /// for the work given [run] that passed its timeout at [timedOutAt], then
  /// gives them back to [scheduled] and the instance.
  ///
  /// An end more than [overrunAllowance] after the timeout is logged as a
  /// warning, `cron work ended after its timeout`, with `overrun_ms`. The wait
  /// is in [overruns] meanwhile, so that a stop of the loop waits for it
  /// within its grace.
  void _holdUntil(
    Future<Outcome> ended,
    DateTime timedOutAt,
    ScheduledCron scheduled,
    CronTry attempt,
    CronRun run,
    RunningLease lease,
  ) {
    _overruns.add(
      ended.then((outcome) async {
        final overrun = outcome.endedAt.difference(timedOutAt);
        if (overrun > overrunAllowance) {
          _log.warning(
            'cron work ended after its timeout',
            fields: {...attempt.fields, 'overrun_ms': overrun.inMilliseconds},
          );
        }
        await _free(scheduled, run, lease);
      }),
    );
  }

  /// Gives back the slot and [lease] that [run] of [scheduled] held, once its
  /// work has ended; it never throws, since [RunningLease.release] does not.
  Future<void> _free(
    ScheduledCron scheduled,
    CronRun run,
    RunningLease lease,
  ) async {
    _runs.remove(run);
    scheduled.lease = null;
    _slots.give();
    await lease.release();
  }

  /// Tells the observer how [attempt] ended in [outcome], planning its retry on
  /// [scheduled] first when it failed and one is left.
  Future<void> _report(
    ScheduledCron scheduled,
    CronTry attempt,
    Outcome outcome,
  ) async {
    if (outcome is Failed) {
      final retryAt = _retryAt(attempt);
      if (retryAt != null) {
        scheduled.retry = PendingRetry(attempt.next, retryAt);
        return _tell(TryRetried(attempt, outcome, retryAt));
      }
    }
    await _tell(TryEnded(attempt, outcome));
  }

  /// When the try after [attempt] starts, or null: no retry policy, none left,
  /// the next occurrence first, or the loop stopping.
  DateTime? _retryAt(CronTry attempt) {
    if (_stopping) return null;
    final cron = attempt.cron;
    return cron.retryPolicy?.retryAt(
      attempt.number,
      Clock.now(),
      cron.scheduled.next(attempt.occurrence),
    );
  }
}
