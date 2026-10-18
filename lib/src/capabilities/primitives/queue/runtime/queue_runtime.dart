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

import 'dart:async';

import 'package:scribe/src/capabilities/primitives/queue/addressing/queue_keys.dart';
import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/consumer/worker.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_client.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/delayed/delayed_jobs.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/delayed/postgres_delayed_jobs.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/delayed/valkey_delayed_jobs.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/departure.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/outbox/queue_outbox.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/outgoing_job.dart';
import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/valkey/valkey.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// The queues of the server once open: their broker, the way out of their
/// jobs, and their consumers.
///
/// Opening the queues builds six things that live and die together, the
/// broker, the delayed jobs, the outbox, the departure they
/// share, the queues by name and one worker per queue. Held as one value,
/// they are replaced, started and stopped as one, and nothing can be read
/// while half of them belong to a previous open.
///
/// [open] checks and declares the queues and answers the runtime; [send]
/// and [cancel] serve a queue it opened and refuse any other, [status] and
/// [drain] look at and empty the queues, and [start] and [stop] run and end
/// the consumers and the loops of the delayed jobs and the outbox.
///
/// `QueueCapability` holds the one of the server and forwards to it; nothing else
/// builds one.
///
/// ```dart
/// final runtime = await QueueRuntime.open(MemoryBroker(), [welcomeEmails]);
/// runtime.start();
/// await runtime.stop();
/// ```
final class QueueRuntime {
  /// A runtime of [_queues] on [broker], parking in [_delayed], whose jobs
  /// leave by [_departure].
  QueueRuntime._(this.broker, this._delayed, this._queues, this._departure)
    : _outbox = QueueOutbox(_departure),
      _workers = [
        for (final queue in _queues.values) queue.worker(broker, _delayed),
      ];

  /// Opens [queues] on [broker], with the keys of Valkey under [prefix],
  /// parking the jobs that wait for their time in Postgres when [durable]
  /// and in Valkey otherwise.
  ///
  /// Each queue is checked and sealed, then it and its dead-letter queue
  /// are declared at the broker, which checks that the broker answers
  /// before the server accepts anything. The migrations of the outbox and
  /// of the delayed jobs are registered once per process, since tests open
  /// the queues again and again.
  ///
  /// Throws a [DuplicateDeclarationError] when two queues share a name, an
  /// [UnregisteredModelError] when the model of a queue is not registered,
  /// and a [StateError] when a queue has no handler or when the broker does
  /// not answer, after closing it.
  static Future<QueueRuntime> open(
    Broker broker,
    List<QueueClient<JsonModel>> queues, {
    required bool durable,
    String prefix = '',
  }) async {
    final byName = <String, QueueClient<JsonModel>>{};
    for (final queue in queues) {
      if (byName.containsKey(queue.name)) {
        throw DuplicateDeclarationError('queue', queue.name);
      }
      queue
        ..requireModel()
        ..requireHandler()
        ..seal();
      byName[queue.name] = queue;
    }
    try {
      for (final queue in queues) {
        await broker.declare(queue.name);
        await broker.declare(queue.deadLetterName);
      }
    } on Object catch (error) {
      await broker.close();
      throw StateError('The queue broker did not answer at start-up: $error');
    }
    final keys = QueueKeys(prefix);
    final delayed = durable
        ? PostgresDelayedJobs(broker)
        : ValkeyDelayedJobs(Valkey.client, broker, keys);
    _log.info(
      'opened',
      fields: {'queues': queues.length, 'durable': durable},
    );
    return QueueRuntime._(
      broker,
      delayed,
      byName,
      Departure(broker, delayed, keys),
    );
  }

  /// How many jobs [send] hands to the broker at once outside a
  /// transaction: enough to hide the round trips of a `pushAll`, few enough
  /// not to open a connection per job.
  static const int _sendConcurrency = 16;

  /// The broker the queues run on.
  final Broker broker;

  /// The jobs waiting for their delay or their retry, in Postgres or Valkey.
  final DelayedJobs _delayed;

  /// The queues given to [open], by name: what [send] and [cancel] check a
  /// queue against, so that a queue the server did not open cannot be
  /// pushed to.
  final Map<String, QueueClient<JsonModel>> _queues;

  /// The way out shared by [send], the outbox and the gates.
  final Departure _departure;

  /// The jobs pushed inside a transaction, waiting for it to commit.
  final QueueOutbox _outbox;

  /// One consumer per queue given to [open].
  final List<Worker<JsonModel>> _workers;

  /// How many messages wait in each queue, `null` where the broker cannot
  /// tell.
  Future<Map<String, int?>> status() async => {
    for (final name in _queues.keys) name: await broker.waiting(name),
  };

  /// Runs every queue until it is empty, delayed jobs that are due
  /// included, and answers how many messages were handled.
  ///
  /// It relays the outbox only when this process wrote to it, so a test
  /// that never opens a transaction needs no database. It stops after a
  /// thousand rounds, so a handler that pushes for ever does not hang a
  /// test.
  Future<int> drain() async {
    var handled = 0;
    for (var turn = 0; turn < 1000; turn++) {
      if (_outbox.written) await _outbox.relay();
      await _delayed.promote();
      var received = 0;
      for (final worker in _workers) {
        received += await worker.turn(wait: Duration.zero);
        await worker.settled();
      }
      if (received == 0) return handled;
      handled += received;
    }
    return handled;
  }

  /// Sends [jobs] to [queue], at once or after [delay].
  ///
  /// Inside a transaction they go to the outbox, published once it
  /// commits; outside, each passes its gate and is published or parked,
  /// sixteen at a time.
  ///
  /// Throws a [BindingError] when [queue] is not the one given to [open]
  /// under its name.
  Future<void> send(
    QueueClient<JsonModel> queue,
    List<OutgoingJob> jobs,
    Duration delay,
  ) async {
    _requireOpened(queue);
    if (Postgres.inTransaction) {
      return _outbox.write(queue.name, jobs, delay);
    }
    for (var start = 0; start < jobs.length; start += _sendConcurrency) {
      await Future.wait([
        for (final job in jobs.skip(start).take(_sendConcurrency))
          _departure.send(queue.name, job, delay),
      ]);
    }
  }

  /// Cancels the job [id] of [queue] while it waits in the outbox or
  /// among the delayed jobs, and answers whether it did.
  ///
  /// Throws a [BindingError] when [queue] is not the one given to [open]
  /// under its name.
  Future<bool> cancel(QueueClient<JsonModel> queue, String id) async {
    _requireOpened(queue);
    final fromOutbox = await _outbox.cancel(queue.name, id);
    final fromDelayed = await _delayed.cancel(id);
    return fromOutbox || fromDelayed;
  }

  /// Starts the consumers, the delayed jobs and the outbox relay.
  void start() {
    for (final worker in _workers) {
      worker.start();
    }
    _delayed.start();
    _outbox.start();
  }

  /// Stops the consumers, the delayed jobs and the outbox relay, waiting
  /// for the jobs that run, then closes the broker.
  Future<void> stop() async {
    await Future.wait([for (final worker in _workers) worker.stop()]);
    await _outbox.stop();
    await _delayed.stop();
    await broker.close();
  }

  /// Throws a [BindingError] unless [queue] is the one given to [open]
  /// under its name, not merely a queue of the same name.
  void _requireOpened(QueueClient<JsonModel> queue) {
    if (!identical(_queues[queue.name], queue)) {
      throw unopened(queue);
    }
  }

  /// The error of a push or a cancel on [queue] while it is not open.
  static BindingError unopened(QueueClient<JsonModel> queue) =>
      BindingError('the queue ${queue.name}', 'QueueCapability.open with it');
}
