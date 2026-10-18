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

import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';

/// A broker held in memory, for the tests of a project.
///
/// A test of a consumer, a retry or a dead letter should run without
/// Valkey, SQS or Pub/Sub, and still meet a broker that behaves like them.
///
/// This broker keeps every promise of the port, checked by
/// `brokerConformity`, in a single process: hidden messages come back once
/// their visibility runs out, with their redelivery count one higher.
/// [bodies] lets a test look into a queue without receiving from it.
///
/// A test gives it to `QueueCapability.openWith` in `setUp`.
///
/// ```dart
/// final broker = MemoryBroker();
/// await QueueCapability.openWith(broker, queues: [welcomeEmails]);
/// await welcomeEmails.push(email);
/// expect(broker.bodies('welcome-emails'), hasLength(1));
/// ```
final class MemoryBroker implements Broker {
  /// The messages of each declared queue, oldest first.
  final Map<String, List<_Message>> _queues = {};

  /// The receipt of the next message published, unique in this broker.
  var _next = 0;

  /// The bodies waiting or in flight in [queue], oldest first.
  List<String> bodies(String queue) => [
    for (final message in _queues[queue] ?? const <_Message>[]) message.body,
  ];

  @override
  Future<void> declare(String queue) async =>
      _queues.putIfAbsent(queue, () => []);

  @override
  Future<void> publish(String queue, String body) async {
    _list(queue).add(_Message(_next++, body));
  }

  @override
  Future<List<ReceivedMessage>> receive(
    String queue, {
    required int max,
    required Duration visibility,
    required Duration wait,
  }) async {
    final deadline = DateTime.now().add(wait);
    while (true) {
      final now = DateTime.now();
      final visible = _list(queue)
          .where((message) => !message.hiddenUntil.isAfter(now))
          .take(max)
          .toList();
      if (visible.isNotEmpty || !now.isBefore(deadline)) {
        return [
          for (final message in visible) message.deliver(now.add(visibility)),
        ];
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  @override
  Future<void> extend(
    String queue,
    ReceivedMessage delivery,
    Duration visibility,
  ) async {
    for (final message in _list(queue)) {
      if (message.id == delivery.receipt) {
        message.hiddenUntil = DateTime.now().add(visibility);
      }
    }
  }

  @override
  Future<void> acknowledge(String queue, ReceivedMessage delivery) async {
    _list(queue).removeWhere((message) => message.id == delivery.receipt);
  }

  @override
  Future<int?> waiting(String queue) async => _list(queue).length;

  @override
  Future<void> close() async {}

  /// The messages of [queue].
  ///
  /// Throws a [StateError] when [queue] was never declared, as a real
  /// broker would refuse it.
  List<_Message> _list(String queue) =>
      _queues[queue] ??
      (throw StateError('The queue $queue was never declared.'));
}

/// A message of a [MemoryBroker], with its deliveries and its hiding.
final class _Message {
  /// The message [id] carrying [body], never delivered.
  _Message(this.id, this.body);

  /// The receipt of this message, unique in its broker.
  final int id;

  /// The text that was published.
  final String body;

  /// How many times this message was handed out.
  int _deliveries = 0;

  /// When this message becomes visible again, in the past when it is.
  DateTime hiddenUntil = DateTime.utc(0);

  /// Hands this message out, hidden until [until], counting the delivery.
  ReceivedMessage deliver(DateTime until) {
    hiddenUntil = until;
    return ReceivedMessage(
      body: body,
      redeliveries: _deliveries++,
      receipt: id,
    );
  }
}
