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

import 'package:scribe/src/clients/valkey/connection/valkey_connection.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/backoff.dart';

/// The journal of the subscriber: broken subscriptions and failed
/// message handlers.
const Logger _log = Logger('valkey');

/// A connection of its own that listens to every Valkey channel matching a
/// pattern, and reopens itself when it breaks.
///
/// A subscribed connection carries nothing else, so it never takes a slot of
/// the pool. Valkey Pub/Sub keeps nothing: a message published while this
/// subscriber is reconnecting is lost, and a listener that cannot afford it
/// needs a queue instead.
///
/// ```dart
/// final subscriber = Valkey.subscribe('rt:*', (channel, payload) {
///   print('$channel: $payload');
/// });
/// await Valkey.client.command(['PUBLISH', 'rt:orders', '{}']);
/// await subscriber.close();
/// ```
final class ValkeySubscriber {
  /// A subscriber to the channels of [url] matching [pattern], which hands
  /// each message to [onMessage] with the channel it was published on.
  ///
  /// It connects right away, and again after each break, waiting from
  /// 100 ms up to 5 s between failed attempts. A failure of the first attempt
  /// fails [ready], which nobody has to await: it is never reported as an
  /// unhandled error. [onResubscribed] runs after each subscription that
  /// follows a break.
  ValkeySubscriber(
    this.url,
    this.pattern,
    this.onMessage, {
    this.onResubscribed,
  }) {
    _subscribed.future.ignore();
    _run = _loop();
  }

  /// Where the subscription connects.
  final ValkeyUrl url;

  /// The glob of channels listened to, as `PSUBSCRIBE` reads it.
  final String pattern;

  /// What receives each message, called in the order Valkey sends them.
  ///
  /// An exception it throws is logged and does not stop the subscription.
  final void Function(String channel, String payload) onMessage;

  /// What runs after each subscription that follows a break, the first one
  /// left out, or null.
  ///
  /// The messages published between the break and the new subscription
  /// are lost, so a listener that holds state built from them, such as the
  /// open sockets of the realtime bus, learns here that it has a gap.
  final void Function()? onResubscribed;

  /// How often an idle subscription asks Valkey for a sign of life, so that a
  /// connection a network device dropped without a word is noticed.
  static const Duration heartbeat = Duration(seconds: 30);

  /// The wait before each new attempt after a failure: 100 ms, doubling up
  /// to 5 s, so a Valkey that restarts is found again within seconds
  /// without being flooded.
  static const Backoff _reconnect = Backoff(
    Duration(milliseconds: 100),
    max: Duration(seconds: 5),
  );

  /// The loop that connects, subscribes and reconnects, which completes once
  /// this subscriber is closed.
  late final Future<void> _run;

  /// What [ready] answers, settled by the first attempt to subscribe or by
  /// [close], whichever comes first.
  final Completer<void> _subscribed = Completer();

  /// What [ready] answers once the first attempt settled: the outcome of
  /// the latest attempt, or null before the first one settles.
  Future<void>? _state;

  /// The connection of the current attempt, or `null` before the first one
  /// opens.
  ValkeyConnection? _connection;

  /// Whether [close] has been called.
  bool _closed = false;

  /// Completes once the subscription is in place, so that a message
  /// published after it is received.
  ///
  /// Before the first attempt settles, it waits for it; afterwards it
  /// answers at once with the outcome of the latest attempt, so a
  /// subscriber whose first attempt failed is ready again as soon as a
  /// later one succeeds, and one whose connection broke is not ready until
  /// it reconnects. It fails with the error of that attempt, a
  /// [ValkeyUnavailable] when Valkey cannot be reached in time and a
  /// [ValkeyCommandFailure] when it refuses the credentials, so that a
  /// caller learns of it within the connection and command timeouts of
  /// [url] instead of waiting for ever. The subscriber keeps trying in the
  /// background all the same. It fails with a [ValkeyUnavailable] once
  /// [close] was called.
  ///
  /// ```dart
  /// try {
  ///   await subscriber.ready;
  /// } on ValkeyException catch (error) {
  ///   print('not subscribed yet: $error');
  /// }
  /// ```
  Future<void> get ready => _state ?? _subscribed.future;

  /// Stops listening and closes the connection.
  Future<void> close() async {
    _closed = true;
    const closed = ValkeyUnavailable('the subscriber is closed');
    if (!_subscribed.isCompleted) _subscribed.completeError(closed);
    _state = Future<void>.error(closed)..ignore();
    await _connection?.close();
    await _run;
  }

  /// Connects and subscribes, then watches the connection, again and again
  /// until [close], with a wait that doubles from 100 ms to 5 s after each
  /// failed attempt; each attempt sets what [ready] answers.
  Future<void> _loop() async {
    var failures = 0;
    while (!_closed) {
      try {
        final connection = await ValkeyConnection.open(url, onPush: _push);
        _connection = connection;
        if (_closed) break;
        await connection.send(['PSUBSCRIBE', pattern]);
        if (_closed) break;
        final resubscribed = _state != null;
        if (!_subscribed.isCompleted) _subscribed.complete();
        _state = Future<void>.value();
        if (resubscribed) onResubscribed?.call();
        failures = 0;
        await _watch(connection);
      } on Object catch (error) {
        if (_closed) break;
        if (!_subscribed.isCompleted) _subscribed.completeError(error);
        _state = Future<void>.error(error)..ignore();
        _log.log(
          LogLevel.warning,
          'subscription broke, reconnecting',
          fields: {'pattern': pattern},
          error: error,
        );
      }
      if (_closed) break;
      failures++;
      await Future<void>.delayed(_reconnect.after(failures));
    }
    await _connection?.close();
  }

  /// Waits until [connection] closes, pinging it every [heartbeat]; a ping
  /// left unanswered closes it.
  Future<void> _watch(ValkeyConnection connection) async {
    while (connection.isOpen && !_closed) {
      await Future.any([connection.done, Future<void>.delayed(heartbeat)]);
      if (connection.isOpen && !_closed) await connection.send(['PING']);
    }
    if (!_closed) throw const _Closed();
  }

  /// Hands a `pmessage` [push] to [onMessage], logging what it throws, and
  /// drops any other push.
  void _push(List<Object?> push) {
    if (push case ['pmessage', _, final String channel, final String payload]) {
      try {
        onMessage(channel, payload);
      } on Object catch (error, stack) {
        _log.error(
          'subscriber failed on a message',
          fields: {'channel': channel},
          error: error,
          stackTrace: stack,
        );
      }
    }
  }
}

/// What [ValkeySubscriber._watch] throws when Valkey closes the connection,
/// so that the loop logs it and reconnects.
final class _Closed implements Exception {
  /// The single instance.
  const _Closed();

  @override
  String toString() => 'Valkey closed the connection';
}
