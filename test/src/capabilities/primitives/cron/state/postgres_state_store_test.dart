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

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/cache_state_store.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/cron_migrations.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/state_store.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../../support/clients.dart';
import '../support/cron_harness.dart';

const System _system = System.trusted('postgres state store test');

void main() {
  final harness = useCronHarness();

  setUpAll(() async {
    await TestDatabase.open();
    Migrations.register('cron', cronMigrations);
    await Postgres.migrate();
  });
  tearDownAll(() async {
    await TestDatabase.close();
    Migrations.reset();
  });
  setUp(() => Postgres.unscopedSql(_system, 'DELETE FROM __cron_state__'));
  tearDown(() => StateStore.current = const CacheStateStore());

  void forgetTheCache() => CacheStore.use(MemoryCacheStore());

  test('keeps a pause across a restart on an empty cache', () async {
    final nightly = everyMinute('nightly', () async {});
    CronCapability.open(crons: [nightly], durable: true);
    await CronCapability.pause(nightly);
    forgetTheCache();
    CronCapability.open(crons: [nightly], durable: true);
    expect((await CronCapability.states()).single.paused, isTrue);
    await CronCapability.resume(nightly);
    expect((await CronCapability.states()).single.paused, isFalse);
  });

  test('skips the occurrences of a cron paused before the restart', () async {
    var runs = 0;
    final paused = everyMinute('held', () async => runs++);
    CronCapability.open(crons: [paused], durable: true);
    await CronCapability.pause(paused);
    forgetTheCache();
    final scheduler = Scheduler([everyMinute('held', () async => runs++)]);
    harness.clock.advance(const Duration(seconds: 30));
    scheduler.tick();
    await scheduler.settled();
    expect(runs, 0);
    expect(harness.messages, contains('occurrence skipped, paused'));
  });

  test('keeps the last success when a later try fails', () async {
    var fail = false;
    final cron = everyMinute('flaky', () async {
      if (fail) throw StateError('down');
    });
    CronCapability.open(crons: [cron], durable: true);
    final scheduler = Scheduler([cron]);
    harness.clock.advance(const Duration(seconds: 30));
    scheduler.tick();
    await scheduler.settled();
    fail = true;
    harness.clock.advance(const Duration(minutes: 1));
    scheduler.tick();
    await scheduler.settled();
    forgetTheCache();
    final state = (await scheduler.states()).single;
    expect(state.lastStatus, CronStatus.failed);
    expect(state.lastError, 'StateError');
    expect(state.lastOccurrence, DateTime.utc(2026, 10, 1, 9, 2));
    expect(state.lastSucceededAt, DateTime.utc(2026, 10, 1, 9, 1));
  });

  test(
    'reads the crons in the order asked, those never seen as fresh',
    () async {
      final seen = everyMinute('seen', () async {});
      final fresh = everyMinute('fresh', () async {});
      CronCapability.open(crons: [fresh, seen], durable: true);
      await CronCapability.pause(seen);
      final states = await CronCapability.states();
      expect([for (final state in states) state.name], ['fresh', 'seen']);
      expect([for (final state in states) state.paused], [false, true]);
      expect(states.first.lastStatus, isNull);
    },
  );
}
