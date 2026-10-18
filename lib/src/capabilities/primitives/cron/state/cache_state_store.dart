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

import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/outcome.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/cron_keys.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/state_store.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/stored_state.dart';
import 'package:scribe/src/capabilities/storage/cache/cache_store.dart';

/// The state of the crons in the store of the cache, three keys per cron,
/// for crons opened without a database.
///
/// A server always has a database, and keeps the state in
/// `PostgresStateStore`, which leaves with a dump. Crons opened without a
/// database, by a test or by an admin route under test, keep it here, where
/// a Valkey that restarts empty forgets the pauses. Three keys rather than
/// one let each write go straight in, without reading first: a failure
/// overwrites the last try without erasing the last success.
///
/// | Key | Holds | Written |
/// | --- | --- | --- |
/// | `cron:state:<name>` | the last try, as JSON | when a try starts and ends |
/// | `cron:success:<name>` | the last success, an instant | when a try succeeds |
/// | `cron:paused:<name>` | the pause | by a pause, removed by a resume |
///
/// The keys are named by `CronKeys`. Every call goes through
/// `CacheStore.current`, so a test that uses the store in memory sees the
/// same keys.
///
/// ```dart
/// StateStore.current = const CacheStateStore();
/// await StateStore.current.pause('nightly-report');
/// ```
final class CacheStateStore implements StateStore {
  /// The store of the state in the cache, which holds nothing itself.
  const CacheStateStore();

  /// How long a state is kept once written: longer than a year, so that a
  /// yearly cron keeps it until its next occurrence.
  static const Duration keep = Duration(days: 400);

  /// How long a pause holds when nobody resumes it: ten years, which is to say
  /// until it is resumed; Valkey needs a lifetime, and none fits a pause.
  static const Duration pauseFor = Duration(days: 3650);

  @override
  Future<void> started(CronTry attempt, DateTime at) => CacheStore.current.set(
    CronKeys(attempt.cron.name).lastTry,
    StateStore.startedJson(attempt, at),
    keep,
  );

  @override
  Future<void> ended(CronTry attempt, Outcome outcome) {
    final keys = CronKeys(attempt.cron.name);
    return CacheStore.current.setMany([
      (keys.lastTry, StateStore.endedJson(attempt, outcome), keep),
      if (outcome is Succeeded)
        (keys.lastSuccess, outcome.endedAt.toIso8601String(), keep),
    ]);
  }

  @override
  Future<void> pause(String name) =>
      CacheStore.current.set(CronKeys(name).paused, '1', pauseFor);

  @override
  Future<void> resume(String name) =>
      CacheStore.current.delete([CronKeys(name).paused]);

  @override
  Future<bool> isPaused(String name) async =>
      await CacheStore.current.get(CronKeys(name).paused) != null;

  @override
  Future<List<StoredState>> read(List<String> names) async {
    final values = await CacheStore.current.getMany([
      for (final name in names) ...[
        CronKeys(name).lastTry,
        CronKeys(name).lastSuccess,
        CronKeys(name).paused,
      ],
    ]);
    return [
      for (var index = 0; index < names.length; index++)
        StateStore.decoded(
          names[index],
          values[index * 3],
          values[index * 3 + 1],
          paused: values[index * 3 + 2] != null,
        ),
    ];
  }
}
