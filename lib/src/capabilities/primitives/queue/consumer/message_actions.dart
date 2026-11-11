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
import 'package:scribe/src/capabilities/primitives/queue/job/envelope.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/delayed/delayed_jobs.dart';
import 'package:scribe/src/capabilities/shared/failure_log.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// What the consumer of one queue does to a message it holds, at the
/// broker and among the delayed jobs.
///
/// Acknowledging, parking for a retry, burying in the dead-letter
/// queue and handing back on stop each take two calls in a precise order,
/// and each must survive the failure of either call. Written once here,
/// that order cannot differ between the places that settle a message.
///
/// It offers four actions, [acknowledge], [park], [bury] and [release].
/// Each action writes before it acknowledges: parking or burying comes
/// first, so a stop in between leaves a duplicate, never a loss. An action
/// that fails is logged, as a warning for an [Exception] and as an error
/// with its trace for anything else, and leaves the message to the broker,
/// which hands it out again once its visibility runs out; none of them
/// throws, whatever the broker or the delayed jobs throw.
///
/// The worker builds one for its queue, and each `Settlement` applies
/// itself through it.
///
/// ```dart
/// final actions = MessageActions(QueueName('emails'), broker, delayed);
/// await actions.park(message, 2, const Duration(seconds: 30));
/// ```
final class MessageActions {
  /// The actions on the messages of [queue], at [broker], parking in
  /// [delayed].
  const MessageActions(this.queue, this.broker, this.delayed);

  /// The name of the queue the messages come from.
  final QueueName queue;

  /// The broker the messages come from.
  final Broker broker;

  /// Where a message waits for its next attempt.
  final DelayedJobs delayed;

  /// The name of the dead-letter queue of [queue], where [bury] publishes.
  QueueName get _dead => queue.dead;

  /// Removes [message] for good, once its job is done.
  Future<void> acknowledge(ReceivedMessage message) async {
    try {
      await broker.acknowledge(queue, message);
    } on Object catch (failure, stackTrace) {
      _log.failure(
        'job done but not acknowledged, it will run again',
        {'queue': queue},
        failure,
        stackTrace,
      );
    }
  }

  /// Parks the job of [message] at [attempt] for [delay], then
  /// acknowledges [message].
  Future<void> park(
    ReceivedMessage message,
    int attempt,
    Duration delay,
  ) async {
    try {
      final next = Envelope.decode(message.body).at(attempt);
      await delayed.park(queue, next.encode(), delay);
      await broker.acknowledge(queue, message);
    } on Object catch (failure, stackTrace) {
      _log.failure(
        'job not parked, left to the broker',
        {'queue': queue, 'attempt': attempt},
        failure,
        stackTrace,
      );
    }
  }

  /// Publishes [message] to the dead-letter queue, then acknowledges it and
  /// logs [reason] as an error.
  Future<void> bury(ReceivedMessage message, String reason) async {
    try {
      await broker.publish(_dead, message.body);
      await broker.acknowledge(queue, message);
      _log.error(
        'job moved to the dead-letter queue',
        fields: {'queue': queue, 'reason': reason},
      );
    } on Object catch (failure, stackTrace) {
      _log.failure(
        'job not moved to the dead-letter queue, left to the broker',
        {'queue': queue},
        failure,
        stackTrace,
      );
    }
  }

  /// Publishes [message] to its queue again, for another instance, then
  /// acknowledges it: what a stopping consumer does with what it received.
  ///
  /// The message is published at the attempt its delivery was, the attempt
  /// of its envelope plus the deliveries the broker made without an
  /// acknowledgement. Published as it came, it would start a new count: a
  /// job that ends every instance it runs on, received again during a
  /// deploy, would forget those deliveries and never reach the dead-letter
  /// queue. A body that is not an envelope is published as it is.
  Future<void> release(ReceivedMessage message) async {
    try {
      await broker.publish(queue, _handedBack(message));
      await broker.acknowledge(queue, message);
    } on Object catch (failure, stackTrace) {
      _log.failure(
        'message received while stopping not handed back, left to the broker',
        {'queue': queue},
        failure,
        stackTrace,
      );
    }
  }

  /// The body [release] publishes for [message]: its envelope at the
  /// attempt of this delivery, or the body as it came when it is not one
  /// or the broker counts no delivery before.
  static String _handedBack(ReceivedMessage message) {
    if (message.redeliveries == 0) return message.body;
    try {
      final envelope = Envelope.decode(message.body);
      return envelope.at(envelope.attempt + message.redeliveries).encode();
    } on FormatException {
      return message.body;
    }
  }
}
