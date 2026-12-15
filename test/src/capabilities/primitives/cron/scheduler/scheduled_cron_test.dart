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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/scheduler/scheduled_cron.dart';
import 'package:test/test.dart';

import '../support/cron_harness.dart';

void main() {
  final harness = useCronHarness();

  group('overdue', () {
    test('flags a cron whose next occurrence never started', () async {
      final heartbeat = everyMinute('heartbeat', () async {});
      final scheduler = Scheduler([heartbeat]);
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      harness.clock.advance(
        const Duration(minutes: 1) + ScheduledCron.lateAfter,
      );
      expect((await scheduler.states()).single.overdue, isFalse);
      harness.clock.advance(const Duration(seconds: 1));
      expect((await scheduler.states()).single.overdue, isTrue);
      await scheduler.pause(heartbeat);
      expect(
        (await scheduler.states()).single.overdue,
        isFalse,
        reason: 'a paused cron is expected not to run',
      );
    });

    test('does not flag a cron no try was ever recorded for', () async {
      final scheduler = Scheduler([everyMinute('newcomer', () async {})]);
      harness.clock.advance(const Duration(days: 3));
      expect((await scheduler.states()).single.overdue, isFalse);
    });
  });
}
