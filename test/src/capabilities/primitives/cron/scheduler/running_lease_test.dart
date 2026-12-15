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
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/scheduler/running_lease.dart';
import 'package:test/test.dart';

import '../support/cron_harness.dart';

void main() {
  final harness = useCronHarness();

  test(
    'never runs an occurrence over the previous one, anywhere in the fleet',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      var runs = 0;
      final cron = everyMinute('long-sweep', () async {
        runs++;
        started.complete();
        await release.future;
      });
      final first = Scheduler([cron]);
      final second = Scheduler([cron]);
      harness.clock.advance(const Duration(seconds: 30));
      first.tick();
      await started.future;
      harness.clock.advance(const Duration(minutes: 1));
      second.tick();
      await second.settled();
      expect(runs, 1);
      expect(
        harness.messages,
        contains('previous occurrence still running elsewhere, skipped'),
      );
      release.complete();
      await first.settled();
    },
  );

  test(
    'keeps the running lock while the work outlives the lease, fleet-wide',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      var runs = 0;
      final cron = everyMinute(
        'long-export',
        timeout: const Duration(hours: 1),
        () async {
          runs++;
          started.complete();
          await release.future;
        },
      );
      final first = Scheduler([cron]);
      final second = Scheduler([cron]);
      harness.clock.advance(const Duration(seconds: 30));
      first.tick();
      await started.future;
      harness.clock.advance(const Duration(seconds: 90));
      first.tick();
      await pumpEventQueue();
      harness.clock.advance(const Duration(seconds: 90));
      second.tick();
      await second.settled();
      expect(
        runs,
        1,
        reason: 'the renewed lease still holds after three minutes',
      );
      release.complete();
      await first.settled();
    },
  );

  test(
    'keeps the running lock until work past its timeout really ends',
    () async {
      final release = Completer<void>();
      var runs = 0;
      final cron = everyMinute(
        'overrun-export',
        timeout: const Duration(milliseconds: 50),
        () async {
          runs++;
          if (runs == 1) await release.future;
        },
      );
      final first = Scheduler([cron]);
      final second = Scheduler([cron]);
      harness.clock.advance(const Duration(seconds: 30));
      first.tick();
      await first.settled();
      expect(
        harness.messages,
        contains('occurrence timed out, its work is asked to stop'),
      );
      harness.clock.advance(const Duration(seconds: 90));
      first.tick();
      await pumpEventQueue();
      harness.clock.advance(const Duration(seconds: 90));
      second.tick();
      await second.settled();
      expect(
        runs,
        1,
        reason: 'the lease is renewed while the timed-out work still runs',
      );
      expect(
        harness.messages,
        contains('previous occurrence still running elsewhere, skipped'),
      );
      release.complete();
      await pumpEventQueue();
      final late = harness.log.entries.singleWhere(
        (e) => e['message'] == 'cron work ended after its timeout',
      );
      expect(late['severity'], 'WARNING');
      expect(late['overrun_ms'], const Duration(minutes: 3).inMilliseconds);
      harness.clock.advance(const Duration(minutes: 1));
      second.tick();
      await second.settled();
      expect(runs, 2, reason: 'the lease is given back once the work ends');
    },
  );

  test(
    'frees the running lock within the lease when its holder dies',
    () async {
      final started = Completer<void>();
      final never = Completer<void>();
      var runs = 0;
      final cron = everyMinute(
        'orphaned',
        timeout: const Duration(hours: 1),
        () async {
          runs++;
          if (!started.isCompleted) started.complete();
          await never.future;
        },
      );
      final dying = Scheduler([cron]);
      final survivor = Scheduler([cron]);
      harness.clock.advance(const Duration(seconds: 30));
      dying.tick();
      await started.future;
      harness.clock.advance(RunningLease.lease + const Duration(seconds: 1));
      survivor.tick();
      await pumpEventQueue();
      expect(runs, 2);
    },
  );
}
