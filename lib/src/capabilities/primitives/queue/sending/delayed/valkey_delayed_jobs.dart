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

import 'package:engine/services.dart' show ValkeyDelayedSet, ValkeyQueueKeys;
import 'package:scribe/src/capabilities/primitives/queue/addressing/queue_keys.dart';
import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/envelope.dart';
import 'package:scribe/src/capabilities/primitives/queue/loop/polling_loop.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/delayed/delayed_jobs.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_client.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// The jobs waiting for their time in a sorted set of Valkey, for queues
/// opened without a database.
///
/// A server always has a database, and parks in `PostgresDelayedJobs`,
/// whose jobs leave with a dump and survive a Valkey that restarts empty.
/// A test that opens the queues without a database has no table to write
/// to, and parks here instead; a job waiting here is lost with the Valkey
/// that holds it.
///
/// Every job waits in one sorted set scored by its due time, indexed by its
/// identifier so that [cancel] reaches it, and a loop publishes the due
/// ones. The set, its index and the debounce pointers are named by [keys],
/// whose prefix is that of `QUEUE_URL`: an environment sharing the Valkey
/// under another prefix never sees these jobs, and never publishes them to
/// its own broker. Four guards, each against a precise failure:
///
/// - the queue is written in the parked member, so any instance can publish
///   it, even one that does not declare that queue;
/// - a due member is leased, published, and only then removed: an instance
///   that dies in between leaves it to be published again once the lease
///   runs out, a duplicate rather than a loss;
/// - a member that cannot be read is removed, with its entry in the index,
///   or it would come back at every turn;
/// - a member that fails to publish does not stop the others, and a turn
///   logs its failures in one line with their count.
///
/// `QueueRuntime.open` builds one on the Valkey of scribe when the queues
/// open without a database.
///
/// ```dart
/// await delayed.park('reminders', body, const Duration(hours: 24));
/// await delayed.cancel(jobId);
/// ```
final class ValkeyDelayedJobs implements DelayedJobs {
  /// Parked jobs in [valkey] under [keys], published to [_broker].
  ValkeyDelayedJobs(ValkeyClient valkey, this._broker, this.keys)
    : _set = ValkeyDelayedSet(valkey, ValkeyQueueKeys(keys.prefix));

  /// The names of the sorted set, its index and the debounce pointers,
  /// all in the slot of `keys.delayed` so that the scripts that touch them
  /// together also run on a Valkey cluster.
  final QueueKeys keys;

  /// The delayed set in the Valkey this was made with, whose scripts, keys
  /// and members the services of `scribe/core` write the same for every
  /// language, one call per step.
  final ValkeyDelayedSet _set;

  /// The broker a due job is published to.
  final Broker _broker;

  /// The loop that publishes due jobs every `DelayedJobs.idle`.
  late final PollingLoop _loop = PollingLoop(
    failure: 'delayed jobs not promoted',
    recovery: 'delayed jobs promoted again',
    turn: () async {
      await promote();
      return DelayedJobs.idle;
    },
  );

  @override
  Future<void> park(String queue, String body, Duration delay) =>
      _set.park(queue, body, id: Envelope.decode(body).id, delay: delay);

  /// Parks [body] for [queue] for [quiet], removing the member the pointer
  /// `{<prefix>q:delayed}:debounce:<queue>:<debounceKey>` names, and points
  /// at the new one.
  ///
  /// The pointer lives for [quiet] and one more `DelayedJobs.lease`, so
  /// that it still names a member being published.
  @override
  Future<void> debounce(
    String queue,
    String debounceKey,
    String body,
    Duration quiet,
  ) => _set.debounce(
    queue,
    debounceKey,
    body,
    id: Envelope.decode(body).id,
    quiet: quiet,
    lease: DelayedJobs.lease,
  );

  @override
  Future<bool> cancel(String id) => _set.cancel(id);

  /// Publishes the due jobs, and answers how many were published.
  ///
  /// The due members are leased, published `DelayedJobs.publishConcurrency`
  /// at a time, then removed in one call with their entries in the index. A
  /// member that cannot be read is removed along with them, logged in one
  /// warning with their count, and a member that fails to publish waits for
  /// the end of its lease.
  @override
  Future<int> promote() async {
    final due = await _set.claim(
      turn: DelayedJobs.turnSize,
      lease: DelayedJobs.lease,
    );
    final done = <(String, String)>[];
    final ready = <_DueJob>[];
    for (final member in due) {
      if (_DueJob.read(member) case final job?) {
        ready.add(job);
      } else {
        done.add((member, _idOf(member)));
      }
    }
    final unreadable = done.length;
    final published = await DelayedJobs.publishAll(_broker, [
      for (final job in ready) (job.queue, job.body),
    ]);
    for (final index in published) {
      done.add((ready[index].member, ready[index].id));
    }
    await _remove(done);
    if (unreadable > 0) {
      _log.warning(
        'removed unreadable delayed jobs',
        fields: {'count': unreadable},
      );
    }
    return due.length == DelayedJobs.turnSize
        ? published.length + await promote()
        : published.length;
  }

  /// Removes each member of [done] from the set, with the entry of its
  /// identifier in the index while it still names that member rather than
  /// a retry parked since, in one call; does nothing when [done] is empty.
  Future<void> _remove(List<(String, String)> done) => _set.remove(done);

  /// The identifier of the job in [member] as far as it can be read, or an
  /// empty string, which names no entry of the index.
  ///
  /// It reads only the `id` of the body, so that a member whose envelope
  /// is refused, an attempt of zero for instance, still loses its entry in
  /// the index along with its place in the set.
  ///
  /// ```dart
  /// _idOf('{"queue":"q","body":"{\"id\":\"01a0\",\"attempt\":0}"}'); // 01a0
  /// _idOf('not json'); // ''
  /// ```
  static String _idOf(String member) {
    try {
      final json = jsonDecode(member) as Map<String, Object?>;
      final body = jsonDecode(json['body']! as String) as Map<String, Object?>;
      return body['id'] as String? ?? '';
    } on Object {
      return '';
    }
  }

  @override
  void start() => _loop.start();

  @override
  Future<void> stop() => _loop.stop();
}

/// A due member of the sorted set of `ValkeyDelayedJobs`, read: what
/// `ValkeyDelayedJobs.promote` needs to publish it, then remove it.
final class _DueJob {
  /// The due [member], going to [queue] with [body], the job [id].
  const _DueJob(this.member, this.queue, this.body, this.id);

  /// The member [member] read, or null when it is not JSON holding a queue
  /// and a body that is an envelope.
  static _DueJob? read(String member) {
    try {
      final json = jsonDecode(member) as Map<String, Object?>;
      final body = json['body']! as String;
      return _DueJob(
        member,
        json['queue']! as String,
        body,
        Envelope.decode(body).id,
      );
    } on Object {
      return null;
    }
  }

  /// The member as the sorted set holds it, which removes it.
  final String member;

  /// The queue the job is published to.
  final String queue;

  /// The envelope of the job, as the broker carries it.
  final String body;

  /// The identifier of the job, which keys its entry in the index.
  final String id;
}
