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
import 'package:scribe/src/capabilities/primitives/queue/consumer/settlement.dart';
import 'package:scribe/src/capabilities/primitives/queue/declaration/job_retry.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/envelope.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/job_id.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/job_interruption.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/queue_message.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_client.dart';
import 'package:scribe/src/capabilities/shared/job_seal.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// The rules that decide what becomes of a message of one queue: whether it
/// can be read, whether its rate limit lets it run now, and how it ends when
/// its handler throws.
///
/// The consumer runs a loop, fills its slots and keeps leases, and none of
/// that depends on why a job is retried, parked or buried. Kept here, the
/// decisions read as one table and are tried without a broker, and the
/// consumer only applies what they answer.
///
/// [read] decodes a delivery, or answers `null` for one to bury as
/// unreadable; [unopened] answers the end of one sealed under a key this
/// instance does not hold yet; [throttled] answers the parking of a job over
/// its rate limit, and whether the whole queue waits with it; [failed] answers the end of a job whose handler threw, retried,
/// snoozed, discarded or out of attempts, and logs it.
///
/// `Worker` builds one for its queue.
///
/// ```dart
/// final judge = JobJudge(queue);
/// final message = judge.read(delivery);
/// final settlement = judge.failed(message!, error, stackTrace);
/// ```
final class JobJudge<T extends JsonModel> {
  /// The rules of [queue], whose retry policy is read once the queue is
  /// sealed.
  JobJudge(this.queue) : _retry = queue.retryPolicy;

  /// How long a job waits when the rate limit of its queue cannot be read,
  /// ten seconds, before it asks again at the same attempt.
  static const Duration limitUnreadable = Duration(seconds: 10);

  /// The shortest wait before a job sealed under a key this instance does
  /// not hold is tried again, one minute, so that its attempts last as long
  /// as a rolling deployment that adds the key.
  static const Duration sealKeyAwaited = Duration(minutes: 1);

  /// The queue whose messages are judged.
  final QueueClient<T> queue;

  /// How a failed job of [queue] is tried again.
  final JobRetry _retry;

  /// The message [delivery] carries, or `null` when it is not a job of this
  /// queue: not an envelope, or data its model refuses.
  ///
  /// Its attempt adds the redeliveries the broker counted to the attempt
  /// the envelope carries, so that a job that brings an instance down every
  /// time still runs out of attempts.
  ///
  /// Throws the [UnknownSealKey] the model throws for a job sealed under a
  /// key this instance does not hold, which [unopened] settles: the job is
  /// not unreadable, this instance is only behind the one that sealed it.
  QueueMessage<T>? read(ReceivedMessage delivery) {
    try {
      final envelope = Envelope.decode(delivery.body);
      return QueueMessage(
        id: JobId<T>.trusted(envelope.id),
        data: Models.read<T>(envelope.data! as Map<String, Object?>),
        attempt: envelope.attempt + delivery.redeliveries,
      );
    } on UnknownSealKey {
      rethrow;
    } on Object {
      return null;
    }
  }

  /// The settlement of [delivery], whose job [read] refused with [error]
  /// since it is sealed under a key this instance does not hold, logged.
  ///
  /// The job is parked at the next attempt for its retry wait, one
  /// [sealKeyAwaited] at least, so that an instance started before a new
  /// key leaves the job to one that holds it; once its attempts are spent,
  /// the key is not coming and the job is buried.
  Settlement unopened(ReceivedMessage delivery, UnknownSealKey error) {
    final attempt =
        Envelope.decode(delivery.body).attempt + delivery.redeliveries;
    final fields = {'queue': queue.name, 'attempt': attempt};
    if (_retry.exhausted(attempt)) {
      _log.error('job sealed under a key not held, buried', fields: fields);
      return const Buried('sealed under an unknown key');
    }
    final wait = _waitAfter(error, attempt);
    final delay = wait > sealKeyAwaited ? wait : sealKeyAwaited;
    _log.warning(
      'job sealed under a key not held, tried again later',
      fields: {...fields, 'retry_in_ms': delay.inMilliseconds},
    );
    return Parked(attempt + 1, delay);
  }

  /// The holding back of [message] when it is over the rate limit of the
  /// queue, or `null` when it may run.
  ///
  /// A queue without a limit answers without a call to Valkey. A limit
  /// that cannot be read, Valkey out of reach for instance, parks the job
  /// at the same attempt for [limitUnreadable], with a warning: the job
  /// did not run, so an outage of the limiter must not burn its attempts
  /// and bury it, nor let it run past a limit nobody could count.
  ///
  /// The whole queue waits with the job when the limit could not be read,
  /// or when every job counts in one bucket: the next job received would be
  /// held back the same way, and parking each one in turn would write the
  /// whole backlog to the delayed jobs, again at each window.
  Future<Throttle?> throttled(QueueMessage<T> message) async {
    final Duration? wait;
    try {
      wait = await queue.rateLimitOf?.waitFor(message.data);
    } on Object catch (error) {
      _log.warning(
        'rate limit not read, job parked at the same attempt',
        fields: {
          'queue': queue.name,
          'job': message.id.value,
          'reason': '${error.runtimeType}',
        },
      );
      return Throttle(
        Parked(message.attempt, limitUnreadable),
        holdsQueue: true,
      );
    }
    if (wait == null) return null;
    return Throttle(
      Parked(message.attempt, wait),
      holdsQueue: queue.rateLimitOf!.sharesOneBucket,
    );
  }

  /// The settlement of [message] after its handler threw [error], logged.
  ///
  /// A `JobDiscarded` buries the job at once and a `JobSnoozed` parks it at
  /// the same attempt; any other error parks it at the next attempt for the
  /// retry wait, or buries it once its attempts are spent.
  Settlement failed(
    QueueMessage<T> message,
    Object error,
    StackTrace stackTrace,
  ) {
    final fields = {
      'queue': queue.name,
      'job': message.id.value,
      'attempt': message.attempt,
    };
    if (error is JobInterruption) {
      return switch (error) {
        JobDiscarded(:final reason) => _discarded(fields, reason),
        JobSnoozed(:final delay) => Parked(message.attempt, delay),
      };
    }
    if (_retry.exhausted(message.attempt)) {
      _log.error(
        'job out of attempts',
        fields: fields,
        error: error,
        stackTrace: stackTrace,
      );
      return const Buried('out of attempts');
    }
    final delay = _waitAfter(error, message.attempt);
    _log.warning(
      'job failed, tried again later',
      fields: {
        ...fields,
        'retry_in_ms': delay.inMilliseconds,
        'reason': '${error.runtimeType}',
      },
    );
    return Parked(message.attempt + 1, delay);
  }

  /// The wait before a job that failed [attempt] with [error] is tried
  /// again, as the [JobRetry] of the queue chooses it.
  ///
  /// The `retryWhen` of the project runs here, on the loop of the queue:
  /// one that throws would leave the error unhandled, which ends the
  /// isolate and with it the server, and the message would only come back
  /// once its lease ran out. Its error is logged instead, and the doubled
  /// wait applies.
  Duration _waitAfter(Object error, int attempt) {
    Duration? chosen;
    try {
      chosen = _retry.chosenAfter(error, attempt);
    } on Object catch (failure, stackTrace) {
      _log.error(
        'retry wait failed, the doubled wait is kept',
        fields: {'queue': queue.name, 'attempt': attempt},
        error: failure,
        stackTrace: stackTrace,
      );
    }
    return chosen ?? _retry.delayFor(attempt);
  }

  /// The burial of a job its handler discarded for [reason], logged with
  /// [fields] as an error.
  Settlement _discarded(Map<String, Object?> fields, String reason) {
    _log.error('job discarded', fields: {...fields, 'reason': reason});
    return const Buried('discarded');
  }
}

/// A job its rate limit holds back: how it is settled, and whether the
/// whole queue waits with it.
///
/// `JobJudge.throttled` answers one, and the consumer parks the job, then
/// stops receiving for the wait of the parking when [holdsQueue].
///
/// ```dart
/// if (await judge.throttled(message) case final throttle?) {
///   await throttle.parking.apply(delivery, actions);
/// }
/// ```
final class Throttle {
  /// The holding back of a job settled by [parking], the whole queue
  /// waiting with it when [holdsQueue].
  const Throttle(this.parking, {required this.holdsQueue});

  /// The parking of the job at the same attempt, for the wait until the
  /// limit comes back.
  final Parked parking;

  /// Whether the queue receives nothing more until [parking] is over.
  final bool holdsQueue;
}
