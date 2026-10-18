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

import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/declaration/queue_name.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// Where a job waits for its time: a push with a delay, a retry, a snooze,
/// a job over its rate limit and a debounced job.
///
/// Pub/Sub has no delay, and SQS one of at most fifteen minutes. A delay
/// of a day, a retry in ten minutes and a debounce must behave the same on
/// the three brokers, so they cannot rest on the broker: the job waits
/// here, and a loop on each instance publishes it once it is due.
///
/// Two places hold the waiting jobs. `PostgresDelayedJobs` writes them in
/// `__queue_delayed__`, so that they leave with a dump of the database and
/// survive a Valkey that restarts empty: it is the one of a server, which
/// always has a database. `ValkeyDelayedJobs` keeps them in a sorted set
/// of Valkey, for a test that opens the queues without a database. Both
/// keep the same promises: a due job is published by one instance at a
/// time, leased for [lease] while it is, and removed only once published,
/// so an instance that dies in between leaves a duplicate, never a loss.
///
/// `QueueRuntime.open` builds one; the consumer, the outbox and the gates
/// park through it, and `QueueClient.cancel` reaches it.
///
/// ```dart
/// await delayed.park('reminders', body, const Duration(hours: 24));
/// await delayed.cancel(jobId);
/// await delayed.promote(); // publishes what is due
/// ```
abstract interface class DelayedJobs {
  /// How long a due job stays out of the other instances' reach while one
  /// publishes it, thirty seconds.
  static const Duration lease = Duration(seconds: 30);

  /// How many due jobs one turn publishes before the next.
  static const int turnSize = 100;

  /// The wait between two turns that found nothing more to publish.
  static const Duration idle = Duration(milliseconds: 500);

  /// How many due jobs a turn publishes at once: enough to hide the round
  /// trips to the broker, few enough not to open a connection per job.
  static const int publishConcurrency = 16;

  /// Parks [body] for [queue], to be published after [delay].
  Future<void> park(String queue, String body, Duration delay);

  /// Parks [body] for [queue] for [quiet], in place of the job of
  /// [debounceKey] still waiting, if any.
  ///
  /// A job already being published when the next one comes runs as well:
  /// a debounce merges the pushes of a burst, it does not promise a single
  /// run.
  Future<void> debounce(
    String queue,
    String debounceKey,
    String body,
    Duration quiet,
  );

  /// Removes the job [id] while it still waits, and answers whether it
  /// did.
  ///
  /// A job whose time came and that is being published may still run.
  Future<bool> cancel(String id);

  /// Publishes the due jobs, and answers how many were published.
  Future<int> promote();

  /// Starts the loop that publishes due jobs every [idle].
  void start();

  /// Stops the loop, once its current turn is over.
  Future<void> stop();

  /// Publishes each of [stuck], a queue and an envelope that failed to
  /// publish too many times, to the dead-letter queue of its queue, and
  /// answers the indexes of those buried.
  ///
  /// A job the broker refuses for good, one of a queue removed from the
  /// provider for instance, would otherwise be published again and again
  /// for ever. One that the dead-letter queue refuses as well, as a broker
  /// out of reach does, is not buried, and the jobs buried are logged as
  /// one error with their count.
  ///
  /// ```dart
  /// final buried = await DelayedJobs.buryAll(broker, [('emails', body)]);
  /// ```
  static Future<List<int>> buryAll(
    Broker broker,
    List<(String, String)> stuck,
  ) async {
    final buried = <int>[];
    await Future.wait([
      for (final (index, (queue, body)) in stuck.indexed)
        broker
            .publish(QueueName.trusted(queue).dead, body)
            .then<void>((_) => buried.add(index), onError: (Object _) {}),
    ]);
    if (buried.isNotEmpty) {
      _log.error(
        'delayed jobs buried after failing to publish too many times',
        fields: {'count': buried.length},
      );
    }
    return buried;
  }

  /// Publishes each of [due], a queue and an envelope, to [broker],
  /// [publishConcurrency] at a time, and answers the indexes of those
  /// published.
  ///
  /// A job that fails to publish does not stop the others, and the turn
  /// logs its failures in one warning with their count, so that a broker
  /// down with a hundred jobs due writes one line, not a hundred.
  ///
  /// ```dart
  /// final published = await DelayedJobs.publishAll(broker, [('emails', body)]);
  /// ```
  static Future<List<int>> publishAll(
    Broker broker,
    List<(String, String)> due,
  ) async {
    final published = <int>[];
    final failures = <String>[];
    for (var start = 0; start < due.length; start += publishConcurrency) {
      final end = start + publishConcurrency < due.length
          ? start + publishConcurrency
          : due.length;
      await Future.wait([
        for (var index = start; index < end; index++)
          broker
              .publish(due[index].$1, due[index].$2)
              .then(
                (_) => published.add(index),
                onError: (Object error) =>
                    failures.add('${due[index].$1}: $error'),
              ),
      ]);
    }
    if (failures.isNotEmpty) {
      _log.warning(
        'delayed jobs not published, tried again later',
        fields: {'count': failures.length, 'reason': failures.first},
      );
    }
    return published;
  }
}
