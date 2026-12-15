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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/report/cron_news.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/report/cron_observer.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/run/cron_retry.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/scheduler/scheduled_cron.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/scheduler/try_runner.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

import '../support/cron_harness.dart';

final class _HangingObserver implements CronObserver {
  const _HangingObserver();

  @override
  Future<void> hear(CronNews news) => Completer<void>().future;
}

void main() {
  final harness = useCronHarness();

  test(
    'gives its lease back when an observer never returns, past its limit',
    () async {
      final runner = TryRunner(
        concurrency: 1,
        observer: const _HangingObserver(),
        observerLimit: const Duration(milliseconds: 50),
      );
      final cron = everyMinute('chatty', () async {});
      final scheduled = ScheduledCron(cron, Clock.now());
      final ran = await runner
          .run(scheduled, CronTry(cron, Clock.now()))
          .timeout(const Duration(seconds: 2), onTimeout: () => false);
      expect(ran, isTrue, reason: 'the try waited for its observer for ever');
      expect(scheduled.isRunning, isFalse);
      expect(
        harness.messages,
        contains('cron observers still running, no longer waited for'),
      );
    },
  );

  test(
    'keeps the occurrences running on an instance under its slots',
    () async {
      var running = 0;
      var peak = 0;
      Future<void> work() async {
        running++;
        peak = running > peak ? running : peak;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        running--;
      }

      final scheduler = Scheduler([
        everyMinute('one', work),
        everyMinute('two', work),
        everyMinute('three', work),
      ], concurrency: 1);
      harness.clock.advance(const Duration(seconds: 30));
      expect(scheduler.tick(), 3);
      await scheduler.settled();
      expect(peak, 1);
    },
  );

  group('retries', () {
    CronClientBuilder hourly(
      String name,
      List<int> attempts, {
      required int failures,
    }) => CronClientBuilder(name)
      ..schedule(Schedule.every(const Duration(hours: 1)))
      ..run((run) async {
        attempts.add(run.attempt);
        if (attempts.length <= failures) throw StateError('broken');
      });

    Iterable<Object?> messages() => harness.messages;

    test('tries a failed occurrence again after a growing wait', () async {
      final attempts = <int>[];
      final scheduler = Scheduler([
        hourly('flaky', attempts, failures: 2)..retry(3),
      ]);
      harness.clock.advance(const Duration(minutes: 59, seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      expect(scheduler.tick(), 0, reason: 'the first retry waits ten seconds');
      harness.clock.advance(CronRetry.firstDelay);
      scheduler.tick();
      await scheduler.settled();
      harness.clock.advance(CronRetry.firstDelay);
      expect(
        scheduler.tick(),
        0,
        reason: 'the second retry waits twenty seconds',
      );
      harness.clock.advance(CronRetry.firstDelay);
      scheduler.tick();
      await scheduler.settled();
      expect(attempts, [1, 2, 3]);
      expect(
        harness.log.entries.where((e) => e['severity'] == 'ERROR'),
        isEmpty,
      );
      expect(
        messages().where((m) => m == 'attempt failed, retried later'),
        hasLength(2),
      );
    });

    test('logs one error once the retries run out', () async {
      final attempts = <int>[];
      final scheduler = Scheduler([
        hourly('doomed', attempts, failures: 99)..retry(1),
      ]);
      harness.clock.advance(const Duration(minutes: 59, seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      harness.clock.advance(CronRetry.firstDelay);
      scheduler.tick();
      await scheduler.settled();
      harness.clock.advance(CronRetry.maxDelay);
      expect(scheduler.tick(), 0);
      expect(attempts, [1, 2]);
      expect(
        harness.log.entries.where((e) => e['severity'] == 'ERROR'),
        hasLength(1),
      );
    });

    test('plans no retry that would start after the next occurrence', () async {
      var runs = 0;
      final scheduler = Scheduler([
        everyMinute('late', () async {
          runs++;
          throw StateError('broken');
        })..retry(2),
      ]);
      harness.clock.advance(const Duration(seconds: 85));
      scheduler.tick();
      await scheduler.settled();
      expect(runs, 1);
      expect(messages(), contains('occurrence failed'));
      expect(messages(), isNot(contains('attempt failed, retried later')));
    });

    test('drops a retry the next occurrence has caught up with', () async {
      final attempts = <int>[];
      final scheduler = Scheduler([
        CronClientBuilder('busy')
          ..schedule(Schedule.every(const Duration(minutes: 1)))
          ..run((
            run,
          ) async {
            attempts.add(run.attempt);
            if (attempts.length == 1) throw StateError('broken');
          })
          ..retry(1),
      ]);
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      harness.clock.advance(const Duration(seconds: 70));
      scheduler.tick();
      await scheduler.settled();
      expect(attempts, [1, 1]);
      expect(
        messages(),
        contains('retry dropped, the next occurrence came first'),
      );
    });

    test('retries a TimeoutException the work throws itself', () async {
      final attempts = <int>[];
      final scheduler = Scheduler([
        CronClientBuilder('remote')
          ..schedule(Schedule.every(const Duration(hours: 1)))
          ..run((
            run,
          ) async {
            attempts.add(run.attempt);
            if (run.attempt == 1) throw TimeoutException('upstream');
          })
          ..retry(1),
      ]);
      harness.clock.advance(const Duration(minutes: 59, seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      harness.clock.advance(CronRetry.firstDelay);
      scheduler.tick();
      await scheduler.settled();
      expect(attempts, [1, 2]);
    });
  });

  group('cancellation', () {
    test('plans no retry for work that fails as the loop stops', () async {
      final started = Completer<void>();
      final scheduler = Scheduler([
        CronClientBuilder('interrupted')
          ..schedule(Schedule.every(const Duration(hours: 1)))
          ..run((
            run,
          ) async {
            started.complete();
            await run.whenCancelled;
            throw StateError('stopped midway');
          })
          ..retry(3),
      ]);
      harness.clock.advance(const Duration(minutes: 59, seconds: 30));
      scheduler.tick();
      await started.future;
      await scheduler.stop();
      expect(harness.messages, contains('occurrence failed'));
      expect(
        harness.messages,
        isNot(contains('attempt failed, retried later')),
      );
    });

    test('asks work past its timeout to stop, and does not retry it', () async {
      final seen = Completer<bool>();
      final cron = CronClientBuilder('stuck')
        ..schedule(Schedule.every(const Duration(minutes: 1)))
        ..run((
          run,
        ) async {
          await run.whenCancelled;
          seen.complete(run.cancelled);
        })
        ..timeout(const Duration(milliseconds: 50))
        ..retry(3);
      final stuck = Scheduler([cron]);
      harness.clock.advance(const Duration(seconds: 30));
      stuck.tick();
      await stuck.settled();
      expect(await seen.future, isTrue);
      expect(
        harness.messages,
        contains('occurrence timed out, its work is asked to stop'),
      );
      expect(
        harness.messages,
        isNot(contains('attempt failed, retried later')),
      );
      await pumpEventQueue();
      expect(
        harness.messages,
        isNot(contains('cron work ended after its timeout')),
        reason: 'work that stops when asked ends within its overrun allowance',
      );
    });

    test('keeps the slot of work past its timeout until it ends', () async {
      final release = Completer<void>();
      var waited = false;
      final scheduler = Scheduler([
        everyMinute(
          'hog',
          timeout: const Duration(milliseconds: 50),
          () => release.future,
        ),
        everyMinute('queued', () async => waited = release.isCompleted),
      ], concurrency: 1);
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(
        harness.messages,
        contains('occurrence timed out, its work is asked to stop'),
      );
      expect(
        harness.messages.where((m) => m == 'occurrence ran'),
        isEmpty,
        reason: 'the only slot is still held by the timed-out work',
      );
      release.complete();
      await scheduler.settled();
      expect(waited, isTrue);
    });

    test('runs no occurrence here beside work past its timeout', () async {
      final release = Completer<void>();
      var runs = 0;
      final scheduler = Scheduler([
        everyMinute('lingering', timeout: const Duration(milliseconds: 50), () {
          runs++;
          return release.future;
        }),
      ]);
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      harness.clock.advance(const Duration(minutes: 1));
      scheduler.tick();
      await scheduler.settled();
      expect(runs, 1);
      expect(
        harness.messages,
        contains('previous occurrence still running here, skipped'),
      );
      release.complete();
      await pumpEventQueue();
    });

    test('stops within its grace when work ignores its timeout', () async {
      final scheduler = Scheduler([
        everyMinute(
          'deaf',
          timeout: const Duration(milliseconds: 50),
          () => Completer<void>().future,
        ),
      ]);
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      final watch = Stopwatch()..start();
      await scheduler.stop(grace: const Duration(milliseconds: 100));
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    });

    test('asks the work running to stop when the loop stops', () async {
      final started = Completer<void>();
      final scheduler = Scheduler([
        CronClientBuilder('patient')
          ..schedule(Schedule.every(const Duration(minutes: 1)))
          ..run((
            run,
          ) async {
            started.complete();
            await run.whenCancelled;
          }),
      ]);
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await started.future;
      final watch = Stopwatch()..start();
      await scheduler.stop();
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    });
  });
}
