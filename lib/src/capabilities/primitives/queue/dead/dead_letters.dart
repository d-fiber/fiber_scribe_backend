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
import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/envelope.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/job_id.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_capability.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_client.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The logger of the package, for the line that counts what [DeadLetters]
/// handled.
const Logger _log = Logger('queue');

/// The dead-letter queue of a queue, read and acted on from code.
///
/// A job out of attempts, discarded or unreadable waits in
/// `<name>-dead` for someone to look at it. Once the cause is fixed, the
/// jobs are run again; when they no longer matter, they are dropped. Doing
/// either by hand in the console of each provider is three procedures for
/// one need.
///
/// [take] hands out dead jobs, hidden from other readers for [take]'s
/// `hold`; each is retried or discarded, and one left alone comes back
/// once its hold runs out. [retryAll] and [purge] do it for every job.
/// The three brokers cannot all list a queue without receiving it, so
/// reading is receiving, the same way on each.
///
/// Read it from the queue, in a `Service` route or a one-off command.
///
/// ```dart
/// for (final dead in await welcomeEmails.deadLetters.take()) {
///   if (dead.data case final email? when email.accountId == fixed) {
///     await dead.retry();
///   }
/// }
/// await welcomeEmails.deadLetters.retryAll();
/// ```
final class DeadLetters<T extends JsonModel> {
  /// The dead-letter queue of [_queue].
  @internal
  DeadLetters(this._queue);

  /// The queue whose dead-letter queue this is.
  final QueueClient<T> _queue;

  /// The most jobs one call to [take] hands out, what SQS returns at once.
  static const int maxTake = 10;

  /// Up to [max] dead jobs, hidden from other readers for [hold].
  ///
  /// Answers an empty list when none is visible. Throws an [ArgumentError]
  /// for a [max] outside 1 to [maxTake].
  Future<List<DeadJob<T>>> take({
    int max = maxTake,
    Duration hold = const Duration(minutes: 1),
  }) async {
    if (max < 1 || max > maxTake) {
      throw ArgumentError.value(max, 'max', 'must be from 1 to $maxTake');
    }
    final messages = await QueueCapability.broker.receive(
      _queue.deadLetterName,
      max: max,
      visibility: hold,
      wait: Duration.zero,
    );
    return [for (final message in messages) DeadJob._read(_queue, message)];
  }

  /// Runs every dead job again from its first attempt, and answers how
  /// many.
  ///
  /// A job that cannot be read is left in the dead-letter queue. A call
  /// handles each dead job once at most: it stops at the first job it
  /// already handled, one that died again as soon as it was retried, or
  /// one it left whose hold ran out, rather than going round for ever.
  /// Pub/Sub may answer an empty pull while jobs remain, so a call that
  /// answers a number can be followed by another until it answers zero.
  Future<int> retryAll() => _each((dead) async {
    if (dead.data == null) return false;
    await dead.retry();
    return true;
  });

  /// Drops every dead job, and answers how many.
  Future<int> purge() => _each((dead) async {
    await dead.discard();
    return true;
  });

  /// How many jobs wait in the dead-letter queue, or `null` where the
  /// broker cannot tell.
  Future<int?> count() => QueueCapability.broker.waiting(_queue.deadLetterName);

  /// Takes the dead jobs until none is visible, or until one comes back
  /// that this call already took, hands each new one to [act], and answers
  /// how many [act] counted.
  ///
  /// A job is known by its identifier, or by its body when it is not a job
  /// envelope; one taken again is left to the end of its hold.
  Future<int> _each(Future<bool> Function(DeadJob<T> dead) act) async {
    var acted = 0;
    final seen = <String>{};
    var again = false;
    while (!again) {
      final batch = await take();
      if (batch.isEmpty) break;
      for (final dead in batch) {
        if (!seen.add(dead.id?.value ?? dead.body)) {
          again = true;
        } else if (await act(dead)) {
          acted++;
        }
      }
    }
    if (acted > 0) {
      _log.info(
        'dead-letter queue handled',
        fields: {'queue': _queue.name, 'jobs': acted},
      );
    }
    return acted;
  }
}

/// A job in a dead-letter queue, held by [DeadLetters.take].
///
/// A dead job is decided on one at a time, often by its data: retry
/// the jobs of the account whose problem is fixed, drop the rest.
///
/// It carries the job read back as its model when it still can be, with
/// the identifier and the attempt it died at, and stays hidden from other
/// readers until [retry], [discard], or the end of its hold.
///
/// A caller takes it, looks at it, and settles it.
///
/// ```dart
/// for (final dead in await welcomeEmails.deadLetters.take()) {
///   if (dead.data == null) {
///     await dead.discard();
///   } else {
///     await dead.retry();
///   }
/// }
/// ```
final class DeadJob<T extends JsonModel> {
  /// The dead job of [_queue] carried by [_message], with the identifier
  /// and the attempt of its [_envelope] and its [data].
  DeadJob._(this._queue, this._message, this._envelope, this.data);

  /// The job [message] carries, with its data read as a `T` when it can
  /// be.
  factory DeadJob._read(QueueClient<T> queue, ReceivedMessage message) {
    try {
      final envelope = Envelope.decode(message.body);
      T? data;
      try {
        data = Models.read<T>(envelope.data! as Map<String, Object?>);
      } on Object {
        data = null;
      }
      return DeadJob._(queue, message, (
        id: JobId<T>.trusted(envelope.id),
        attempt: envelope.attempt,
      ), data);
    } on FormatException {
      return DeadJob._(queue, message, null, null);
    }
  }

  /// The queue the job is retried to.
  final QueueClient<T> _queue;

  /// The message of the dead-letter queue, which [retry] and [discard]
  /// acknowledge.
  final ReceivedMessage _message;

  /// The identifier and the attempt the envelope of the job carries, or
  /// `null` when the message is not a job envelope at all: the two are
  /// known together or not at all.
  final ({JobId<T> id, int attempt})? _envelope;

  /// The identifier the job had in its queue, or `null` when the message is
  /// not a job envelope at all.
  JobId<T>? get id => _envelope?.id;

  /// The job, or `null` when its data no longer reads as a `T`.
  final T? data;

  /// The attempt the job was at when it died, or `null` for a message that
  /// is not a job envelope.
  int? get attempt => _envelope?.attempt;

  /// The message as the broker carries it, for a job that cannot be read.
  String get body => _message.body;

  /// Publishes this job to its queue again, from its first attempt and
  /// with its identifier, then removes it from the dead-letter queue.
  ///
  /// Throws a [StateError] for a job whose data cannot be read: it would
  /// die again at once.
  Future<void> retry() async {
    if (data == null) {
      throw StateError('A dead job of ${_queue.name} cannot be read.');
    }
    final again = Envelope.decode(_message.body).at(1);
    await QueueCapability.broker.publish(_queue.name, again.encode());
    await QueueCapability.broker.acknowledge(_queue.deadLetterName, _message);
  }

  /// Removes this job from the dead-letter queue for good.
  Future<void> discard() =>
      QueueCapability.broker.acknowledge(_queue.deadLetterName, _message);
}
