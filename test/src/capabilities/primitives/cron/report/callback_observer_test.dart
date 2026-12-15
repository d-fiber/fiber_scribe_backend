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
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/run/cron_retry.dart';
import 'package:test/test.dart';

import '../support/cron_harness.dart';

void main() {
  final harness = useCronHarness();

  group('callbacks', () {
    List<CronEvent> record(
      void Function(Future<void> Function(CronEvent event) callback) on,
    ) {
      final seen = <CronEvent>[];
      on((event) async => seen.add(event));
      return seen;
    }

    Future<void> runOnce(Scheduler scheduler) async {
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await scheduler.settled();
    }

    test('tells when a try starts and when it succeeds', () async {
      final started = record(CronCapability.onStarted);
      final succeeded = record(CronCapability.onSucceeded);
      await runOnce(Scheduler([everyMinute('announced', () async {})]));
      expect(started.single.status, CronStatus.running);
      expect(started.single.duration, isNull);
      expect(succeeded.single.cron, 'announced');
      expect(succeeded.single.occurrence, DateTime.utc(2026, 10, 1, 9, 1));
      expect(succeeded.single.attempt, 1);
      expect(succeeded.single.status, CronStatus.succeeded);
      expect(succeeded.single.duration, isNotNull);
    });

    test(
      'calls the start, then the end, after the log line of the try',
      () async {
        final order = <String>[];
        CronCapability.onStarted((event) async => order.add('started'));
        CronCapability.onSucceeded((event) async {
          order.add('succeeded');
          if (harness.messages.contains('occurrence ran')) order.add('logged');
        });
        await runOnce(
          Scheduler([everyMinute('ordered', () async => order.add('work'))]),
        );
        expect(
          order,
          ['started', 'work', 'succeeded', 'logged'],
          reason: 'the log tells the try before any callback hears it',
        );
      },
    );

    test('calls several callbacks in the order they were given', () async {
      final order = <int>[];
      CronCapability.onSucceeded((event) async => order.add(1));
      CronCapability.onSucceeded((event) async => order.add(2));
      await runOnce(Scheduler([everyMinute('twice', () async {})]));
      expect(order, [1, 2]);
    });

    test(
      'tells a failure once the retries run out, with its type only',
      () async {
        final failed = record(CronCapability.onFailed);
        final order = <String>[];
        CronCapability.onFailed((event) async => order.add('callback'));
        final reactions = <CronEvent>[];
        final scheduler = Scheduler([
          CronClientBuilder('sinking')
            ..schedule(Schedule.every(const Duration(hours: 1)))
            ..run((_) async => throw StateError('password=hunter2'))
            ..retry(1)
            ..onFailure((failure) async {
              reactions.add(failure);
              order.add('reaction');
            }),
        ]);
        harness.clock.advance(const Duration(minutes: 59, seconds: 30));
        scheduler.tick();
        await scheduler.settled();
        expect(failed, isEmpty, reason: 'a try that is retried tells nothing');
        harness.clock.advance(CronRetry.firstDelay);
        scheduler.tick();
        await scheduler.settled();
        expect(failed.single.attempt, 2);
        expect(failed.single.status, CronStatus.failed);
        expect(failed.single.error, 'StateError');
        expect(failed.single.toJson().toString(), isNot(contains('hunter2')));
        expect(reactions.single.attempt, 2);
        expect(order, ['callback', 'reaction']);
      },
    );

    test('tells a try that timed out as a failure', () async {
      final failed = record(CronCapability.onFailed);
      await runOnce(
        Scheduler([
          CronClientBuilder('overrun')
            ..schedule(Schedule.every(const Duration(minutes: 1)))
            ..run((run) => run.whenCancelled)
            ..timeout(const Duration(milliseconds: 20)),
        ]),
      );
      expect(failed.single.status, CronStatus.timedOut);
    });

    test('tells why an occurrence was skipped', () async {
      final skipped = record(CronCapability.onSkipped);
      final release = Completer<void>();
      final started = Completer<void>();
      final cron = everyMinute('contested', () async {
        started.complete();
        await release.future;
      });
      final busy = Scheduler([cron]);
      final idle = Scheduler([cron]);
      final quiet = everyMinute('halted', () async {});
      final halted = Scheduler([quiet]);
      await halted.pause(quiet);
      harness.clock.advance(const Duration(seconds: 30));
      busy.tick();
      await started.future;
      await idle.trigger(cron);
      halted.tick();
      await halted.settled();
      expect(skipped.map((e) => (e.cron, e.skip)), [
        ('contested', CronSkip.runningElsewhere),
        ('halted', CronSkip.paused),
      ]);
      release.complete();
      await busy.settled();
    });

    test('keeps going when a reaction or a callback throws', () async {
      final heard = <String>[];
      CronCapability.onFailed((_) async => throw StateError('callback'));
      CronCapability.onFailed((event) async => heard.add(event.cron));
      var runs = 0;
      final scheduler = Scheduler([
        everyMinute('resilient', () async {
          runs++;
          throw StateError('work');
        })..onFailure((_) async => throw StateError('reaction')),
      ]);
      await runOnce(scheduler);
      harness.clock.advance(const Duration(seconds: 30));
      await runOnce(scheduler);
      expect(runs, 2);
      expect(heard, ['resilient', 'resilient']);
      expect(harness.messages, contains('failure reaction failed'));
      final failure = harness.log.entries.firstWhere(
        (e) => e['message'] == 'callback failed',
      );
      expect(failure['callback'], 'failed');
      expect(failure['cron'], 'resilient');
    });

    test('forgets every callback on reset', () async {
      final started = record(CronCapability.onStarted);
      CronCapability.reset();
      await runOnce(Scheduler([everyMinute('forgotten', () async {})]));
      expect(started, isEmpty);
    });
  });
}
