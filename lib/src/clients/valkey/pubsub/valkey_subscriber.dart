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

import 'package:engine/services.dart' as engine;
import 'package:scribe/src/clients/valkey/valkey_exception.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The journal of the subscriber: broken subscriptions and failed
/// message handlers.
const Logger _log = Logger('valkey');

/// A connection of its own that listens to every Valkey channel matching a
/// pattern, and reopens itself when it breaks, its breaks and the failures
/// of its listener written to the journal under the scope `valkey`.
///
/// The subscription runs in Rust (`engine.ValkeySubscriber`): it pings an
/// idle connection every [heartbeat], and reconnects after each break,
/// waiting from 100 ms up to 5 s between failed attempts. A subscribed
/// connection carries nothing else, so it never takes a connection of the
/// client. Valkey Pub/Sub keeps nothing: a message published while this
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
  /// It connects right away. A failure of the first attempt fails [ready],
  /// which nobody has to await: it is never reported as an unhandled
  /// error. [onResubscribed] runs after each subscription that follows a
  /// break.
  ValkeySubscriber(
    this.url,
    this.pattern,
    this.onMessage, {
    this.onResubscribed,
  }) : _subscription = engine.ValkeySubscriber(
         url,
         pattern,
         (channel, payload) => _deliver(onMessage, channel, payload),
         onResubscribed: onResubscribed,
         onBroken: (error) => _log.log(
           LogLevel.warning,
           'subscription broke, reconnecting',
           fields: {'pattern': pattern},
           error: error,
         ),
       );

  /// Where the subscription connects.
  final engine.ValkeyUrl url;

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

  /// The subscription in Rust.
  final engine.ValkeySubscriber _subscription;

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
  Future<void> get ready => _subscription.ready;

  /// Stops listening and closes the connection.
  Future<void> close() => _subscription.close();

  /// Hands a message to [onMessage], logging what it throws, so that a
  /// listener that fails on one message does not stop the subscription.
  static void _deliver(
    void Function(String channel, String payload) onMessage,
    String channel,
    String payload,
  ) {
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
