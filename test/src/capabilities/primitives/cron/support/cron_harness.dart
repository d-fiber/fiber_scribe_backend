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
import 'package:fiber_scribe_backend/process.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

/// The fake clock, the store in memory and the recorded log every test of
/// the crons runs on.
final class CronHarness {
  /// The clock, at 09:00:30 on the 1st of October 2026 when a test starts.
  late FixedClock clock;

  /// The lines logged during the test.
  late LogRecorder log;

  /// The messages logged during the test, in order.
  Iterable<Object?> get messages => log.entries.map((e) => e['message']);
}

/// A [CronHarness] set up before each test of the calling file, and put
/// back after it, with the callbacks of the crons forgotten.
CronHarness useCronHarness() {
  final harness = CronHarness();
  setUp(() {
    harness
      ..clock = FixedClock(DateTime.utc(2026, 10, 1, 9, 0, 30))
      ..log = LogRecorder();
    Clock.use(harness.clock.now);
    CacheStore.use(MemoryCacheStore());
    Logger.configure(sink: harness.log.call);
  });
  tearDown(() {
    CronCapability.reset();
    Clock.reset();
    CacheStore.use(null);
    Logger.reset();
  });
  return harness;
}

/// A cron named [name] that runs [work] every minute, waited for [timeout].
CronClientBuilder everyMinute(
  String name,
  Future<void> Function() work, {
  Duration timeout = const Duration(minutes: 10),
}) => CronClientBuilder(name)
  ..schedule(Schedule.every(const Duration(minutes: 1)))
  ..run((_) => work())
  ..timeout(timeout);
