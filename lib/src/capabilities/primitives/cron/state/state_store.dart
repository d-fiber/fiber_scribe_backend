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

import 'dart:convert';

import 'package:scribe/src/capabilities/primitives/cron/run/cron_status.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/outcome.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/cache_state_store.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/stored_state.dart';
import 'package:scribe/src/capabilities/shared/failure_log.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the crons, whose lines carry the scope `cron`.
const Logger _log = Logger('cron');

/// Where the fleet keeps what it knows of each cron: its last try, its last
/// success, and its pause.
///
/// The state must be readable by every instance, whichever ran the try, and
/// the pause must hold across the fleet and across restarts. A pause is a
/// decision a person took, and a project that moves to another host with a
/// dump of its database must find its paused crons still paused.
///
/// Two stores keep it. `PostgresStateStore` writes one row per cron in
/// `__cron_state__`, which leaves with the data: it is the one of a server,
/// which always has a database. `CacheStateStore` writes three keys per
/// cron in the store of the cache, for crons opened without a database, a
/// test for one. `CronCapability.open` sets [current]; the observer of the
/// state writes through it, and `Scheduler` reads and pauses through it.
///
/// ```dart
/// await StateStore.current.started(attempt, Clock.now());
/// await StateStore.current.ended(attempt, outcome);
/// final stored = await StateStore.current.read(['auth-sweep', 'nightly-report']);
/// ```
abstract interface class StateStore {
  /// The store the crons of this process use, [CacheStateStore] until
  /// `CronCapability.open` says otherwise.
  static StateStore current = const CacheStateStore();

  /// Records that [attempt] started at [at], which `CronState.lastStatus` then
  /// shows as running.
  Future<void> started(CronTry attempt, DateTime at);

  /// Records how [attempt] ended, in [outcome], and the success when it
  /// succeeded, in one round trip.
  ///
  /// Only the type of what it threw is kept: a message may carry a secret, and
  /// the state is there to be shown.
  Future<void> ended(CronTry attempt, Outcome outcome);

  /// Pauses the cron [name] across the fleet, until [resume].
  Future<void> pause(String name);

  /// Resumes the cron [name] across the fleet; a cron not paused stays as it
  /// is.
  Future<void> resume(String name);

  /// Whether the cron [name] is paused, read before each occurrence and each
  /// retry.
  Future<bool> isPaused(String name);

  /// What the store holds about each of the crons [names], in one round trip,
  /// in the same order.
  ///
  /// A cron whose last try or last success cannot be decoded, a JSON written
  /// by hand or by an older version, reads as one no try was recorded for,
  /// with its pause, and is logged as `state not read`: one bad value never
  /// hides the states of the other crons.
  ///
  /// Throws what the store throws when it does not answer.
  Future<List<StoredState>> read(List<String> names);

  /// The JSON of [attempt] started at [at], as both stores keep a last try.
  ///
  /// ```dart
  /// StateStore.startedJson(attempt, at); // {"occurrence":...,"status":"running",...}
  /// ```
  static String startedJson(CronTry attempt, DateTime at) => jsonEncode({
    ..._tryOf(attempt),
    'status': CronStatus.running.name,
    'started_at': at.toIso8601String(),
  });

  /// The JSON of [attempt] ended in [outcome], with the type of its error
  /// and never its message, as both stores keep a last try.
  static String endedJson(CronTry attempt, Outcome outcome) {
    final error = outcome.error;
    return jsonEncode({
      ..._tryOf(attempt),
      'status': outcome.status.name,
      'started_at': outcome.startedAt.toIso8601String(),
      'finished_at': outcome.endedAt.toIso8601String(),
      'duration_ms': outcome.duration.inMilliseconds,
      if (error != null) 'error': '${error.runtimeType}',
    });
  }

  /// The state of the cron [name] decoded from the JSON of its last try
  /// [lastTry] and the instant [lastSuccess], [paused] or not.
  ///
  /// A value that cannot be decoded is logged as `state not read`, and the
  /// state falls back to one with no try recorded and the same pause.
  static StoredState decoded(
    String name,
    String? lastTry,
    String? lastSuccess, {
    required bool paused,
  }) {
    try {
      return StoredState.decode(
        lastTry == null ? null : jsonDecode(lastTry) as Map<String, Object?>,
        lastSuccess,
        paused: paused,
      );
    } on Object catch (error, stackTrace) {
      _log.failure('state not read', {'cron': name}, error, stackTrace);
      return StoredState.decode(null, null, paused: paused);
    }
  }

  /// The fields that name [attempt] in the JSON of a state.
  static Map<String, Object?> _tryOf(CronTry attempt) => {
    'occurrence': attempt.occurrence.toIso8601String(),
    'attempt': attempt.number,
  };
}
