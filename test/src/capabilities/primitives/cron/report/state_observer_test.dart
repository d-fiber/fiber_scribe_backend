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
import 'package:test/test.dart';

import '../support/cron_harness.dart';
import '../support/stores.dart';

void main() {
  final harness = useCronHarness();

  group('states', () {
    test('knows only the next occurrence of a cron that never ran', () async {
      final scheduler = Scheduler([everyMinute('fresh', () async {})]);
      final state = (await scheduler.states()).single;
      expect(state.name, 'fresh');
      expect(state.next, DateTime.utc(2026, 10, 1, 9, 1));
      expect(state.lastStatus, isNull);
      expect(state.lastSucceededAt, isNull);
    });

    test('shows a try running, then how it ended, to any instance', () async {
      final release = Completer<void>();
      final started = Completer<void>();
      final cron = everyMinute('watched', () async {
        started.complete();
        await release.future;
      });
      final runner = Scheduler([cron]);
      final observer = Scheduler([cron]);
      harness.clock.advance(const Duration(seconds: 30));
      runner.tick();
      await started.future;
      final running = (await observer.states()).single;
      expect(running.lastStatus, CronStatus.running);
      expect(running.lastOccurrence, DateTime.utc(2026, 10, 1, 9, 1));
      expect(running.lastFinishedAt, isNull);
      harness.clock.advance(const Duration(seconds: 2));
      release.complete();
      await runner.settled();
      final done = (await observer.states()).single;
      expect(done.lastStatus, CronStatus.succeeded);
      expect(done.lastDuration, const Duration(seconds: 2));
      expect(done.lastSucceededAt, DateTime.utc(2026, 10, 1, 9, 1, 2));
    });

    test(
      'reads the states of the other crons past one that cannot be decoded',
      () async {
        final scheduler = Scheduler([
          everyMinute('healthy', () async {}),
          everyMinute('garbled', () async {}),
          everyMinute('renamed', () async {}),
        ]);
        harness.clock.advance(const Duration(seconds: 30));
        scheduler.tick();
        await scheduler.settled();
        const keep = Duration(days: 1);
        await CacheStore.current.set('cron:state:garbled', '{not json', keep);
        await CacheStore.current.set(
          'cron:state:renamed',
          '{"status":"exploded","attempt":"one"}',
          keep,
        );
        await CacheStore.current.set('cron:paused:renamed', '1', keep);
        final states = await scheduler.states();
        expect(states.map((state) => state.name), [
          'healthy',
          'garbled',
          'renamed',
        ]);
        expect(states[0].lastStatus, CronStatus.succeeded);
        expect(states[1].lastStatus, isNull);
        expect(states[2].lastStatus, isNull);
        expect(states[2].paused, isTrue, reason: 'the pause is its own key');
        expect(
          harness.log.entries
              .where((e) => e['message'] == 'state not read')
              .map((e) => (e['fields'] as Map?)?['cron'] ?? e['cron']),
          ['garbled', 'renamed'],
        );
      },
    );

    test(
      'keeps the last success past a failure, and only the error type',
      () async {
        var runs = 0;
        final scheduler = Scheduler([
          everyMinute('wobbly', () async {
            if (++runs == 2) throw StateError('secret token abc');
          }),
        ]);
        harness.clock.advance(const Duration(seconds: 30));
        scheduler.tick();
        await scheduler.settled();
        harness.clock.advance(const Duration(minutes: 1));
        scheduler.tick();
        await scheduler.settled();
        final state = (await scheduler.states()).single;
        expect(state.lastStatus, CronStatus.failed);
        expect(state.lastError, 'StateError');
        expect(state.lastSucceededAt, DateTime.utc(2026, 10, 1, 9, 1));
        expect(state.toJson().toString(), isNot(contains('secret')));
      },
    );

    test(
      'runs the work, and the next, when the state store throws an Error',
      () async {
        CacheStore.use(StatelessStore(clientClosed));
        var runs = 0;
        final scheduler = Scheduler([
          everyMinute('unrecorded', () async => runs++),
        ]);
        harness.clock.advance(const Duration(seconds: 30));
        scheduler.tick();
        await scheduler.settled();
        expect(runs, 1);
        final line = harness.log.entries.firstWhere(
          (e) => e['message'] == 'state not written',
        );
        expect(line['severity'], 'ERROR');
        expect(line['stack_trace'], isNotNull);
        harness.clock.advance(const Duration(minutes: 1));
        scheduler.tick();
        await scheduler.settled();
        expect(runs, 2);
      },
    );

    test('runs the work when the state cannot be written', () async {
      CacheStore.use(StatelessStore());
      var runs = 0;
      final scheduler = Scheduler([
        everyMinute('unrecorded', () async => runs++),
      ]);
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      expect(runs, 1);
      expect(
        harness.messages,
        contains('state not written'),
      );
    });
  });
}
