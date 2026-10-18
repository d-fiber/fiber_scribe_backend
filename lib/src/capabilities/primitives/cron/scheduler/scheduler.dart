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

import 'package:scribe/src/capabilities/primitives/cron/cron_client.dart';
import 'package:scribe/src/capabilities/primitives/cron/cron_event.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/callback_observer.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/cron_news.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/cron_observer.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/log_observer.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/observer_chain.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/state_observer.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/scheduler/occurrence_starter.dart';
import 'package:scribe/src/capabilities/primitives/cron/scheduler/scheduled_cron.dart';
import 'package:scribe/src/capabilities/primitives/cron/scheduler/try_runner.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/cron_state.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/state_store.dart';
import 'package:scribe/src/capabilities/shared/in_flight.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The logger of the crons, whose lines carry the scope `cron`.
const Logger _log = Logger('cron');

/// The loop of the crons on one instance: it knows when each fires next, and
/// starts an occurrence once the fleet agrees it is this instance's.
///
/// Every instance of the server runs the same crons, and each occurrence must
/// run once across the fleet, however many instances there are. No
/// instance is a leader: each runs this loop, computes the same instants, and
/// the locks in Valkey decide which one runs an occurrence. Three guards, each
/// against its own risk:
///
/// | Guard | Reach | Against |
/// | --- | --- | --- |
/// | the occurrence lock | the fleet | two instances reaching the same occurrence together |
/// | the running lease | the fleet | an occurrence starting while the previous one still runs |
/// | the slots | this instance | many crons firing in the same minute and filling the process |
///
/// The loop decides when. It sleeps until the earliest start or retry of
/// its crons, thirty seconds at most, wakes, and for each cron starts what is
/// due: a retry, the latest occurrence, which [OccurrenceStarter] starts after
/// checking the pause and taking the occurrence lock. [TryRunner] runs a try, and the observers tell the log, the
/// state and the callbacks how it went. It also pauses, resumes and triggers a
/// cron, and reads their states.
///
/// A project never builds one; `CronCapability.open` does, and `CronCapability.start` and
/// `CronCapability.close` start and stop it. Tests build them directly: two schedulers on the same crons
/// and the same store in memory are two instances, and [tick] runs what is due
/// without starting the loop.
///
/// ```dart
/// final first = Scheduler([cleanup]);
/// final second = Scheduler([cleanup]);
/// clock.advance(const Duration(minutes: 1));
/// first.tick();
/// second.tick();
/// await Future.wait([first.settled(), second.settled()]); // cleanup ran once
/// ```
final class Scheduler {
  /// A scheduler for [crons], running at most [concurrency] tries at once on
  /// this instance.
  ///
  /// Each cron is sealed as it is read: its settings can no longer change.
  /// Throws a [DuplicateDeclarationError] when two crons share a name, since
  /// the name is the key of their locks, and an [ArgumentError] for a
  /// [concurrency] under one, which would leave every try waiting for ever.
  Scheduler(List<CronClient> crons, {int concurrency = 20})
    : this._(
        TryRunner(concurrency: _checked(concurrency), observer: _observer),
        crons,
        concurrency,
      );

  /// A scheduler for [crons] whose tries [_runner] runs, at most
  /// [concurrency] at once.
  Scheduler._(this._runner, List<CronClient> crons, this.concurrency)
    : _starter = OccurrenceStarter(_runner, _observer),
      _crons = _schedule(crons);

  /// How many tries run at once on this instance; the others wait for a slot,
  /// first come first served. 20 unless `CronCapability.open` says otherwise.
  final int concurrency;

  /// The longest the loop sleeps, thirty seconds, so that a change of the
  /// clock, a late start or a pause is noticed within that time, and the
  /// running leases are renewed.
  static const Duration maxSleep = Duration(seconds: 30);

  /// The shortest the loop sleeps, so that it never spins on an instant already
  /// past.
  static const Duration minSleep = Duration(milliseconds: 50);

  /// The observers of every try, in the order they are told: the log, then the
  /// state, then the callbacks, so that a callback that reads the state finds the
  /// try it hears about. A new reader of the tries is one more entry here.
  static const CronObserver _observer = ObserverChain([
    LogObserver(),
    StateObserver(),
    CallbackObserver(),
  ]);

  /// The crons of this instance, each with its next occurrence and its retry.
  final List<ScheduledCron> _crons;

  /// The runner of the tries, shared by every cron so that they share the slots.
  final TryRunner _runner;

  /// The step that starts a due occurrence or retry once the fleet gives it
  /// to this instance.
  final OccurrenceStarter _starter;

  /// The work started and not yet ended, which [settled] and [stop] wait for.
  final InFlight _running = InFlight();

  /// Whether the loop runs: true from [start] to [stop].
  bool _active = false;

  /// The timer of the next wake, cancelled by [stop].
  Timer? _timer;

  /// The [concurrency] given, once checked to be at least one.
  ///
  /// Throws an [ArgumentError] otherwise.
  static int _checked(int concurrency) {
    if (concurrency < 1) {
      throw ArgumentError.value(
        concurrency,
        'concurrency',
        'must be 1 or more',
      );
    }
    return concurrency;
  }

  /// The crons [crons], each scheduled from now.
  ///
  /// Throws a [DuplicateDeclarationError] when two share a name.
  static List<ScheduledCron> _schedule(List<CronClient> crons) {
    final names = <String>{};
    for (final cron in crons) {
      if (!names.add(cron.name)) {
        throw DuplicateDeclarationError('cron', cron.name);
      }
    }
    final now = Clock.now();
    return [for (final cron in crons) ScheduledCron(cron, now)];
  }

  /// Starts the loop; a second call does nothing.
  ///
  /// `CronCapability.start` calls it once the migrations ran.
  void start() {
    if (_active) return;
    _active = true;
    _loop();
  }

  /// Stops the loop, asks the work running to stop, and waits up to [grace] for
  /// it, work past its timeout included.
  ///
  /// A retry not yet started is dropped, and a try that fails now is not
  /// retried. Work still running when [grace] passes keeps running without
  /// being waited for, and its running lease, no longer renewed, expires on
  /// its own within `RunningLease.lease`. `CronCapability.close` calls it on `SIGTERM`;
  /// Cloud Run kills the container ten seconds later, hence eight by default.
  Future<void> stop({Duration grace = const Duration(seconds: 8)}) async {
    _active = false;
    _timer?.cancel();
    for (final scheduled in _crons) {
      scheduled.retry = null;
    }
    _runner.stop();
    await Future.wait([
      ..._running.futures,
      ..._runner.overruns,
    ]).timeout(grace, onTimeout: () => const []);
  }

  /// Starts every occurrence and every retry due by now, and answers how many
  /// it started.
  ///
  /// Only the latest due occurrence of each cron starts: those missed while the
  /// loop slept are skipped, not caught up, and the occurrence started is the
  /// one the rest of the fleet is starting too. A retry that the next
  /// occurrence has caught up with is dropped. It also renews the running
  /// leases of this instance.
  ///
  /// The loop calls it at each wake; a test calls it after moving the clock:
  ///
  /// ```dart
  /// clock.advance(const Duration(minutes: 1));
  /// expect(scheduler.tick(), 1);
  /// await scheduler.settled();
  /// ```
  int tick() {
    final now = Clock.now();
    var started = 0;
    for (final scheduled in _crons) {
      if (scheduled.takeRetry(now) case final retry?) {
        if (retry.isOvertakenAt(now)) {
          _track(
            _observer.hear(TrySkipped(retry.attempt, CronSkip.retryDropped)),
          );
        } else {
          _track(_starter.retry(scheduled, retry.attempt));
          started++;
        }
      }
      if (scheduled.takeDue(now) case final occurrence?) {
        _track(
          _starter.fire(scheduled, CronTry(scheduled.cron, occurrence)),
        );
        started++;
      }
      scheduled.lease?.renewIfDue(now);
    }
    return started;
  }

  /// Waits for every occurrence started so far to end or time out, for a test
  /// that checks what the work did.
  ///
  /// Work past its timeout is not waited for, so that this future completes
  /// within the timeouts of the crons even for work that never ends; its slot
  /// and lease stay taken until it does.
  Future<void> settled() => _running.settled();

  /// The state of each cron, as the fleet last wrote it, in the order they were
  /// given, read in one round trip.
  ///
  /// `CronCapability.states()` calls it; see [CronState] for what each field says.
  Future<List<CronState>> states() async {
    final stored = await StateStore.current.read([
      for (final scheduled in _crons) scheduled.cron.name,
    ]);
    final now = Clock.now();
    return [
      for (final (index, scheduled) in _crons.indexed)
        scheduled.stateFrom(stored[index], now),
    ];
  }

  /// Pauses [cron] across the fleet: its occurrences and retries are skipped
  /// until [resume], and the work running goes on.
  ///
  /// ```dart
  /// await scheduler.pause(digest);
  /// ```
  ///
  /// Throws an [ArgumentError] for a cron this scheduler was not given.
  Future<void> pause(CronClient cron) =>
      StateStore.current.pause(_scheduled(cron).cron.name);

  /// Resumes [cron] across the fleet, from its next occurrence; the
  /// occurrences skipped while it was paused are not caught up.
  ///
  /// Throws an [ArgumentError] for a cron this scheduler was not given.
  Future<void> resume(CronClient cron) =>
      StateStore.current.resume(_scheduled(cron).cron.name);

  /// Runs [cron] now, on this instance, paused or not, and answers once its
  /// try ends whether it ran.
  ///
  /// The try is given the instant it starts as its occurrence, and does not run
  /// while the previous one still runs, here or elsewhere: it answers false
  /// then. It takes no occurrence lock, since a single call asks for it.
  ///
  /// ```dart
  /// final ran = await scheduler.trigger(nightlyReport);
  /// ```
  ///
  /// Throws an [ArgumentError] for a cron this scheduler was not given.
  Future<bool> trigger(CronClient cron) {
    final scheduled = _scheduled(cron);
    final attempt = CronTry(scheduled.cron, Clock.now());
    _log.info('occurrence triggered', fields: attempt.fields);
    final work = _runner.run(scheduled, attempt);
    _track(work);
    return work;
  }

  /// The cron named [name] among those of this scheduler, or null when none
  /// has it.
  ///
  /// It is the way from a name received as text, in the path of an admin
  /// route, to the cron the other methods take; the null forces the caller to
  /// answer an unknown name.
  ///
  /// ```dart
  /// final cron = scheduler.find('daily-digest');
  /// if (cron != null) await scheduler.pause(cron);
  /// ```
  CronClient? find(String name) {
    for (final scheduled in _crons) {
      if (scheduled.cron.name == name) return scheduled.cron;
    }
    return null;
  }

  /// The schedule of [cron] on this instance.
  ///
  /// Throws an [ArgumentError] when this scheduler was not given [cron], a
  /// cron declared but left out of the list given to `CronCapability.open`.
  ScheduledCron _scheduled(CronClient cron) => _crons.firstWhere(
    (scheduled) => identical(scheduled.cron, cron),
    orElse: () => throw ArgumentError.value(
      cron.name,
      'cron',
      'was not given to CronCapability.open',
    ),
  );

  /// Keeps [work] in [_running] until it ends, and logs what it throws.
  ///
  /// The work never throws on its own, since each boundary below it catches
  /// what it can throw; what escapes anyway is a fault of the scheduler, logged
  /// as `cron work failed`, an error with its trace, rather than left as an
  /// uncaught error of the zone. What [_running] holds never fails, so
  /// [settled] and [stop] never throw for it.
  void _track(Future<void> work) => _running.add(
    work.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) => _log.error(
        'cron work failed',
        error: error,
        stackTrace: stackTrace,
      ),
    ),
  );

  /// Runs [tick], then sleeps until the earliest start or retry of the crons,
  /// between [minSleep] and [maxSleep], and does it again until [stop].
  void _loop() {
    if (!_active) return;
    tick();
    final now = Clock.now();
    final soonest = _crons.isEmpty
        ? now.add(maxSleep)
        : _crons
              .map((scheduled) => scheduled.wake)
              .reduce((a, b) => a.isBefore(b) ? a : b);
    var sleep = soonest.difference(now);
    if (sleep > maxSleep) sleep = maxSleep;
    if (sleep < minSleep) sleep = minSleep;
    _timer = Timer(sleep, _loop);
  }
}
