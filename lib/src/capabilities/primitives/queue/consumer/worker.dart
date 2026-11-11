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
import 'dart:math';

import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/consumer/job_judge.dart';
import 'package:scribe/src/capabilities/primitives/queue/consumer/leases.dart';
import 'package:scribe/src/capabilities/primitives/queue/consumer/message_actions.dart';
import 'package:scribe/src/capabilities/primitives/queue/consumer/settlement.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/queue_message.dart';
import 'package:scribe/src/capabilities/primitives/queue/loop/polling_loop.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_client.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/delayed/delayed_jobs.dart';
import 'package:scribe/src/capabilities/shared/in_flight.dart';
import 'package:scribe/src/capabilities/shared/job_seal.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// The loop that consumes one queue on this instance.
///
/// A job is only worth its push once something runs it, on whichever
/// instance has room, without running more at once than the queue allows,
/// and without losing it when the handler throws, the instance dies or the
/// server stops.
///
/// It keeps up to `concurrency` handlers running, asks the broker for
/// as many messages as there are free slots, hands them to the handler in
/// groups of its size, and settles each message once its group is done:
///
/// | End | Settlement |
/// | --- | --- |
/// | success | [Acknowledged] |
/// | failure with attempts left | [Parked] at the next attempt, for the retry wait |
/// | `JobSnoozed`, over the rate limit, or a rate limit not read | [Parked] at the same attempt |
/// | sealed under a key this instance does not hold | [Parked] at the next attempt, a minute at least |
/// | failure on the last attempt, `JobDiscarded`, unreadable | [Buried] |
///
/// `JobJudge` decides the settlement of each message, and the worker
/// applies it. A job held back by a limit that every job of the queue
/// shares, or by a limit that cannot be read, stops the loop from
/// receiving until the job's wait is over: every job received meanwhile
/// would only be parked in turn. While a handler runs, its messages stay
/// hidden by [Leases]. A handler past its timeout is settled as failed, but keeps its slot
/// until it really ends: Dart cannot stop it, and handing its slot to the
/// next message would run more handlers at once than the concurrency of
/// the queue, against a provider that counts them.
/// A message that cannot be settled at all is left to the broker, which
/// hands it out again once its visibility runs out.
///
/// `QueueClient.worker` builds one per queue, and `QueueCapability.open` starts them
/// with the lifecycle; a test calls [turn] directly.
///
/// ```dart
/// final worker = Worker<Note>(queue, broker, delayed);
/// await worker.turn(wait: Duration.zero);
/// await worker.settled();
/// ```
final class Worker<T extends JsonModel> {
  /// A worker consuming [queue] from [broker], parking in [delayed], and
  /// hiding the messages it holds for [lease] at a time.
  Worker(
    this.queue,
    this.broker,
    DelayedJobs delayed, {
    this.lease = defaultLease,
  }) : _actions = MessageActions(queue.name, broker, delayed),
       _leases = Leases(queue.name, broker, lease),
       _judge = JobJudge(queue);

  /// The queue consumed.
  final QueueClient<T> queue;

  /// The broker the messages come from.
  final Broker broker;

  /// How long a message stays hidden from other instances without news of
  /// its handler: the visibility asked at each receive, and renewed every
  /// third of it while the handler runs.
  final Duration lease;

  /// The lease of every queue, one minute.
  ///
  /// Short enough that the job of a dead instance comes back within a
  /// minute, long enough that a renewal lost to a slow network does not let
  /// it go: two more renewals come before it runs out. Pub/Sub refuses a
  /// deadline under ten seconds.
  static const Duration defaultLease = Duration(minutes: 1);

  /// The longest one call to the broker waits for a first message.
  static const Duration wait = Duration(seconds: 5);

  /// What this worker does to the messages it holds.
  final MessageActions _actions;

  /// The visibility of the messages whose handlers run.
  final Leases _leases;

  /// What becomes of each message: readable or not, held back by the rate
  /// limit, and how it ends when its handler throws.
  final JobJudge<T> _judge;

  /// The groups whose handlers run, one future each, which wake the loop as
  /// they end.
  late final InFlight _running = InFlight(onDone: _wake);

  /// The handlers settled as failed past their timeout and still running,
  /// one future each, which keep their slot and wake the loop as they end.
  ///
  /// [settled] does not wait for them, so that a drain in a test is not
  /// held by a handler that never returns.
  late final InFlight _overruns = InFlight(onDone: _wake);

  /// How many slots the handlers running hold, past their timeout or not.
  int get _taken => _running.length + _overruns.length;

  /// Completed when a group ends, or when the worker stops, to wake a loop
  /// waiting for a free slot.
  Completer<void>? _freed;

  /// Whether [stop] was called since [start], after which what arrives is
  /// handed back rather than run.
  bool _stopping = false;

  /// When the loop may receive again, after a job held back by a rate
  /// limit the whole queue waits for, or `null` when it may now.
  DateTime? _heldUntil;

  /// Completed by [stop], to wake a loop waiting for [_heldUntil].
  Completer<void>? _released;

  /// The loop of turns, waiting for a free slot when every slot is taken.
  late final PollingLoop _loop = PollingLoop(
    failure: 'queue not reachable',
    recovery: 'queue reachable again',
    fields: {'queue': queue.name},
    turn: () async {
      final held = _heldUntil?.difference(DateTime.now()) ?? Duration.zero;
      if (held > Duration.zero) {
        await Future.any([
          Future<void>.delayed(held),
          (_released = Completer<void>()).future,
        ]);
      } else if (_taken >= queue.maxConcurrency) {
        await (_freed = Completer<void>()).future;
      } else {
        await turn();
      }
      return Duration.zero;
    },
  );

  /// Starts consuming.
  void start() {
    _stopping = false;
    _loop.start();
  }

  /// Stops asking for messages, and waits up to [grace] for the handlers
  /// running.
  ///
  /// A message received after the stop is published again at once rather
  /// than run. A handler still running after [grace] is left behind: its
  /// lease is no longer renewed, and its message comes back after one
  /// lease.
  Future<void> stop({Duration grace = const Duration(seconds: 8)}) async {
    if (!_loop.running) return;
    _stopping = true;
    final stopped = _loop.stop();
    _wake();
    final released = _released;
    if (released != null && !released.isCompleted) released.complete();
    await Future.wait([
      stopped,
      _running.settled(),
    ]).timeout(grace, onTimeout: () => const []);
    _leases.cancelAll();
  }

  /// Runs one turn: receives what fits in the free slots and starts it.
  ///
  /// Answers how many messages were received, waiting up to [wait] for a
  /// first one. The loop calls it, and `QueueCapability.drain` calls it without a
  /// wait to empty a queue without starting the loop. A turn with every
  /// slot taken answers zero at once, without asking the broker, so that
  /// no more handlers run than the concurrency of the queue.
  Future<int> turn({Duration wait = Worker.wait}) async {
    final size = queue.handler.size;
    final slots = queue.maxConcurrency - _taken;
    if (slots <= 0) return 0;
    final deliveries = await broker.receive(
      queue.name,
      max: min(slots * size, 10),
      visibility: lease,
      wait: wait,
    );
    if (_stopping) {
      for (final delivery in deliveries) {
        unawaited(_actions.release(delivery));
      }
      return deliveries.length;
    }
    for (var start = 0; start < deliveries.length; start += size) {
      final end = min(start + size, deliveries.length);
      _running.add(_guarded(deliveries.sublist(start, end)));
    }
    return deliveries.length;
  }

  /// Settles [deliveries], logging what [_settle] throws instead of
  /// letting it escape.
  ///
  /// Nothing awaits a group but [settled], so a fault left in a group
  /// would be an unhandled error, which ends the isolate and with it the
  /// server. The messages of a group that failed this way are left to the
  /// broker, which hands them out again once their lease runs out, counted
  /// as one more delivery.
  Future<void> _guarded(List<ReceivedMessage> deliveries) =>
      _settle(deliveries).then<void>(
        (_) {},
        onError: (Object error, StackTrace stackTrace) => _log.error(
          'queue work failed, its messages are left to the broker',
          fields: {'queue': queue.name, 'count': deliveries.length},
          error: error,
          stackTrace: stackTrace,
        ),
      );

  /// Waits for every handler started so far.
  Future<void> settled() => _running.settled();

  /// Stops the loop from receiving for [wait], or longer when it is held
  /// already.
  void _hold(Duration wait) {
    final until = DateTime.now().add(wait);
    final held = _heldUntil;
    if (held == null || until.isAfter(held)) _heldUntil = until;
  }

  /// Wakes a loop waiting for a free slot.
  void _wake() {
    final freed = _freed;
    if (freed != null && !freed.isCompleted) freed.complete();
  }

  /// Runs the handler on the readable messages of [deliveries] that the
  /// rate limit lets through, then settles every one of them.
  ///
  /// The messages a handler ran are settled all at once rather than one
  /// after the other, so that a batch of ten costs one wait on the broker,
  /// not ten; each settlement stands alone and never throws. A handler
  /// that failed keeps its slot in [_overruns] until it ends, which for
  /// one past its timeout comes later.
  Future<void> _settle(List<ReceivedMessage> deliveries) async {
    final ready = <(ReceivedMessage, QueueMessage<T>)>[];
    for (final delivery in deliveries) {
      final QueueMessage<T>? message;
      try {
        message = _judge.read(delivery);
      } on UnknownSealKey catch (error) {
        await _judge.unopened(delivery, error).apply(delivery, _actions);
        continue;
      }
      if (message == null) {
        await const Buried('unreadable').apply(delivery, _actions);
        continue;
      }
      if (await _judge.throttled(message) case final throttle?) {
        if (throttle.holdsQueue) _hold(throttle.parking.delay);
        await throttle.parking.apply(delivery, _actions);
      } else {
        ready.add((delivery, message));
      }
    }
    if (ready.isEmpty) return;
    final work = Future.sync(
      () => queue.handler.run([for (final (_, message) in ready) message]),
    );
    try {
      await _leases.hold(
        [for (final (delivery, _) in ready) delivery],
        () => work.timeout(queue.processingTimeout),
      );
    } on Object catch (error, stackTrace) {
      await Future.wait([
        for (final (delivery, message) in ready)
          _judge.failed(message, error, stackTrace).apply(delivery, _actions),
      ]);
      _overruns.add(work.then<void>((_) {}, onError: (Object _) {}));
      return;
    }
    await Future.wait([
      for (final (delivery, _) in ready)
        const Acknowledged().apply(delivery, _actions),
    ]);
  }
}
