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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/departure.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/outgoing_job.dart';
import 'package:scribe/src/capabilities/storage/cache/drivers/valkey_cache_store.dart';
import 'package:scribe/src/clients/valkey/valkey.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// A rule a job passes when it leaves for the broker, and that may hold it
/// back.
///
/// Some work must not run twice in a window, a reminder to an account
/// for instance, and some must run once after a burst, an index rebuilt
/// after a series of edits. Applied when the job is pushed, inside a
/// transaction that then rolls back, such a rule would take a key for a
/// job that never existed and drop the real one that follows.
///
/// [UniqueGate] lets one job per key through within its span, and
/// [DebounceGate] holds a job for a quiet span and replaces it with the
/// next one of the same key. A gate is applied where the job really
/// departs, at push outside a transaction and at relay inside one; the
/// outbox stores it next to the job, as [toJson] writes it. The class is
/// sealed, so [JobGate.fromJson] reads back every kind.
///
/// `QueueClient.unique` and `QueueClient.debounce` give each job its gate, and a
/// `Departure` passes the job through it.
///
/// ```dart
/// const gate = UniqueGate('account-42', Duration(hours: 1));
/// await gate.pass('reminders', OutgoingJob(id, body, gate), Duration.zero,
///     departure);
/// ```
@immutable
sealed class JobGate {
  /// A gate on [key], holding it for [span], built by a subclass.
  const JobGate(this.key, this.span);

  /// The gate [json] describes, as [toJson] wrote it.
  ///
  /// Throws a [FormatException] for anything else.
  factory JobGate.fromJson(Map<String, Object?> json) => switch (json) {
    {'unique': final String key, 'ms': final int ms} => UniqueGate(
      key,
      Duration(milliseconds: ms),
    ),
    {'debounce': final String key, 'ms': final int ms} => DebounceGate(
      key,
      Duration(milliseconds: ms),
    ),
    _ => throw const FormatException('not a job gate'),
  };

  /// The longest key a project may give a gate, so that no job makes the
  /// keys of Valkey grow at will.
  static const int maxKeyLength = 200;

  /// The key the project gave for the job, which jobs of one queue share
  /// when they are the same work.
  final String key;

  /// How long the gate holds its key.
  final Duration span;

  /// This gate as the outbox stores it.
  Map<String, Object?> toJson();

  /// Sends [job] to [queue] through this gate, out by [departure] after
  /// [delay] when it lets it through.
  Future<void> pass(
    String queue,
    OutgoingJob job,
    Duration delay,
    Departure departure,
  );

  /// The [key] given, once checked to be 1 to [maxKeyLength] characters
  /// without a NUL character.
  ///
  /// Postgres holds no NUL character, neither in the `jsonb` gate of an
  /// outbox row nor in the `debounce_key` of a delayed job: a key with one
  /// would fail inside the database with an error naming neither the key
  /// nor the queue, in a transaction and for every debounce, while the
  /// same push outside a transaction would pass. It is refused here, the
  /// same way on every path.
  ///
  /// Throws an [ArgumentError] when [key] is empty, longer than
  /// [maxKeyLength], or holds U+0000.
  ///
  /// ```dart
  /// JobGate.checked('account 7'); // 'account 7'
  /// JobGate.checked('a\u0000b'); // throws an ArgumentError
  /// ```
  static String checked(String key) {
    if (key.isEmpty || key.length > maxKeyLength) {
      throw ArgumentError.value(
        key,
        'key',
        'must be 1 to $maxKeyLength characters',
      );
    }
    if (key.contains('\u0000')) {
      throw ArgumentError.value(key, 'key', 'holds a NUL character');
    }
    return key;
  }
}

/// A gate that lets one job per [key] through within [span], and drops the
/// others.
final class UniqueGate extends JobGate {
  /// A gate holding [key] for [span] once a job went through.
  const UniqueGate(super.key, super.span);

  @override
  Map<String, Object?> toJson() => {'unique': key, 'ms': span.inMilliseconds};

  /// Takes the Valkey key `<prefix>q:unique:<queue>:<key>` for [span] if it
  /// is free, and sends [job]; drops it, with a log line, if another job
  /// holds it.
  ///
  /// The prefix is that of `QUEUE_URL`, through `Departure.keys`, so that
  /// two environments sharing one Valkey never drop each other's jobs.
  ///
  /// The key is a lock of the Valkey cache store, taken by
  /// `ValkeyCacheStore.claimOrKeep` under the identifier of [job]: a key
  /// that already holds this identifier lets the job through again. The
  /// relay of the outbox may send a job a second time, when the turn that
  /// sent it rolled back after the job left, and the job must not then be
  /// dropped as the duplicate of itself; any other job of the key still is.
  ///
  /// Once the job has left, the key expires on its own and is never
  /// released early: a job that fails in its handler or goes to the
  /// dead-letter queue does not open the gate before [span], and a gate is
  /// never stuck for good. A departure that throws, a broker or a Valkey
  /// out of reach, frees the key before the error goes on to the caller, so
  /// that the push tried again, with an identifier of its own, is not
  /// dropped as a duplicate of a job that never left.
  ///
  /// ```dart
  /// await gate.pass('reminders', job, Duration.zero, departure);
  /// ```
  @override
  Future<void> pass(
    String queue,
    OutgoingJob job,
    Duration delay,
    Departure departure,
  ) async {
    final locks = ValkeyCacheStore(Valkey.client);
    final gateKey = departure.keys.unique(queue, key);
    if (!await locks.claimOrKeep(gateKey, job.id, span)) {
      _log.info('duplicate job dropped', fields: {'queue': queue});
      return;
    }
    try {
      await departure.leave(queue, job.body, delay);
    } on Object {
      await _release(locks, queue, gateKey, job.id);
      rethrow;
    }
  }

  /// Deletes [gateKey] of [queue] from [locks] if it still holds [token],
  /// so that a job never frees a key another one took after it expired.
  ///
  /// A release that fails is logged and left to the expiry of the key, so
  /// that the caller sees the error of the departure rather than this one.
  Future<void> _release(
    ValkeyCacheStore locks,
    String queue,
    String gateKey,
    String token,
  ) async {
    try {
      await locks.release(gateKey, token);
    } on Object catch (error) {
      _log.warning(
        'unique key of a failed job not freed, held until it expires',
        fields: {'queue': queue, 'reason': '$error'},
      );
    }
  }
}

/// A gate that holds a job for [span] of quiet, and replaces it with the
/// next job of the same [key] pushed meanwhile.
final class DebounceGate extends JobGate {
  /// A gate waiting [span] after the last job of [key].
  const DebounceGate(super.key, super.span);

  @override
  Map<String, Object?> toJson() => {
    'debounce': key,
    'ms': span.inMilliseconds,
  };

  /// Parks [job] for [span], removing the job of [key] still parked; the
  /// push [delay] is ignored, since [span] is the delay.
  @override
  Future<void> pass(
    String queue,
    OutgoingJob job,
    Duration delay,
    Departure departure,
  ) => departure.delayed.debounce(queue, key, job.body, span);
}
