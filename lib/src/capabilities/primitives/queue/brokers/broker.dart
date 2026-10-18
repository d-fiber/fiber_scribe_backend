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

/// The broker under every queue: where messages wait, and who hands them
/// out.
///
/// The three targets each have their own service, Valkey Streams on a
/// VPS, Pub/Sub on Google Cloud, SQS on AWS. The package talks to all three
/// through this one port, so a queue behaves the same wherever it runs.
///
/// A broker carries text and nothing else. Retries, delays and dead
/// letters are decided above it, the same way whatever the broker; it only
/// stores, hands out, hides for a while, and forgets once acknowledged.
/// Every method may throw a `ValkeyException` or a `CloudException` when the
/// broker cannot be reached.
///
/// `QueueCapability.open` picks one from `QUEUE_URL`; a test passes a
/// `MemoryBroker` to `QueueCapability.openWith`. A new broker passes
/// `brokerConformity`.
///
/// ```dart
/// final broker = ValkeyBroker(ValkeyUrl.parse('valkey://:secret@localhost:6379'));
/// await broker.declare('emails');
/// await broker.publish('emails', body);
/// final messages = await broker.receive(
///   'emails',
///   max: 10,
///   visibility: const Duration(minutes: 1),
///   wait: const Duration(seconds: 5),
/// );
/// await broker.acknowledge('emails', messages.single);
/// ```
abstract interface class Broker {
  /// Makes sure [queue] exists, creating it when this broker is allowed to.
  ///
  /// Throws a [StateError] naming [queue] when it does not exist and cannot
  /// be created.
  Future<void> declare(String queue);

  /// Adds [body] to [queue].
  Future<void> publish(String queue, String body);

  /// Up to [max] messages of [queue], each hidden from other receivers for
  /// [visibility].
  ///
  /// It waits at most [wait] for a first message, and answers an empty list
  /// when none came. A message not acknowledged before its [visibility]
  /// runs out is handed out again, with [ReceivedMessage.redeliveries] one
  /// higher.
  Future<List<ReceivedMessage>> receive(
    String queue, {
    required int max,
    required Duration visibility,
    required Duration wait,
  });

  /// Hides [message] from other receivers of [queue] for [visibility]
  /// more, counted from now.
  ///
  /// The consumer calls it while a handler still runs, so that a long job
  /// is not handed to a second instance, and a dead instance's job comes
  /// back after one short visibility instead of the whole timeout. It does
  /// not count as a redelivery.
  Future<void> extend(
    String queue,
    ReceivedMessage message,
    Duration visibility,
  );

  /// Removes [message] from [queue] for good.
  Future<void> acknowledge(String queue, ReceivedMessage message);

  /// How many messages [queue] holds, or null when this broker cannot tell
  /// without another service.
  Future<int?> waiting(String queue);

  /// Closes the connections, failing the calls still waiting.
  Future<void> close();
}

/// A message handed out by a [Broker], held until it is acknowledged or
/// its visibility runs out.
@immutable
final class ReceivedMessage {
  /// A message of [body], handed out [redeliveries] times before, which
  /// [receipt] acknowledges.
  const ReceivedMessage({
    required this.body,
    required this.redeliveries,
    required this.receipt,
  });

  /// The text that was published.
  final String body;

  /// How many times the broker handed this message out before, without an
  /// acknowledgement.
  ///
  /// It comes from the broker, not from the message, so an instance that
  /// died while holding the message still counts.
  final int redeliveries;

  /// What the broker needs to acknowledge this message: a stream entry, a
  /// receipt handle, an acknowledgement identifier.
  final Object receipt;
}
