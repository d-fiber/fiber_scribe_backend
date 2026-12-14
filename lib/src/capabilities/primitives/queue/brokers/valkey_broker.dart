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

import 'dart:io';

import 'package:engine/services.dart' show ValkeyBrokerHandle;
import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The logger of the package, for the warnings on a consumer group made
/// again and on stream entries without a body.
const Logger _log = Logger('queue');

/// A broker on Valkey Streams, for the VPS.
///
/// The VPS already runs Valkey for the cache, and its streams carry
/// what the package needs from a broker: acknowledgement, claiming a
/// message whose holder died, and a delivery counter. A dedicated broker
/// would be one more container to run and back up.
///
/// Each queue is a stream, `<prefix>q:<name>` (`QueueKeys.stream`), read by
/// one consumer group, `workers`. A message read and not acknowledged stays
/// pending in the group; once it has been pending longer than its
/// visibility, the next receiver claims it, and the group's own delivery
/// counter gives [ReceivedMessage.redeliveries]. An acknowledged message is
/// removed from the stream, so the stream holds what is waiting or in
/// flight, and nothing else.
///
/// The commands are sent by `engine-services` (`ValkeyBrokerHandle`). A
/// read that waits for messages holds its connection until it returns,
/// so each queue reads on a connection of its own, and publishing,
/// acknowledging and claiming share a small pool. A read asked not to wait
/// sends no `BLOCK` at all: `BLOCK 0` would mean waiting forever.
///
/// The visibility is the reader's: a message is claimed by whoever reads
/// with a visibility shorter than the time it has been pending.
///
/// A Valkey that restarts without persistence, fails over to a replica that
/// had not received the group yet, or is flushed loses the group with the
/// stream, and every read then fails with `NOGROUP`. A read that meets it
/// declares the queue again, which creates the stream and the group, and
/// reads once more, so that the queue goes on without a restart of the
/// server; what the stream held is lost with it, while the jobs of the
/// outbox and the delayed jobs, which live in Postgres, are not.
///
/// An entry without a `body` field, which only another writer of the stream
/// can leave, is acknowledged and deleted as soon as it is read, and logged:
/// left pending, it would be claimed again on every receive for ever. An
/// entry deleted while pending needs nothing of the kind, since claiming it
/// removes it from the group.
///
/// `QueueCapability.open` builds it from a `valkey://` address.
///
/// ```dart
/// final broker = ValkeyBroker(ValkeyUrl.parse('valkey://:secret@queue:6379'));
/// await QueueCapability.openWith(broker, queues: [welcomeEmails]);
/// ```
final class ValkeyBroker implements Broker {
  /// A broker on the Valkey at [url], whose streams start with [prefix], the
  /// `prefix` of `QUEUE_URL`.
  ValkeyBroker(ValkeyUrl url, {String prefix = ''})
    : _broker = ValkeyBrokerHandle(
        url,
        prefix: prefix,
        consumer: '${Platform.localHostname}-$pid-${Identifier.next()}',
      );

  /// The consumer group every instance reads in.
  static const String group = 'workers';

  /// The number of entries a dead-letter stream keeps, the oldest dropped
  /// first.
  ///
  /// Valkey keeps everything in memory, and a defect that buries every job
  /// would otherwise fill it. Each buried job is also logged.
  static const int deadLetterCap = 10000;

  /// The broker in `engine-services`.
  final ValkeyBrokerHandle _broker;

  @override
  Future<void> declare(String queue) => _broker.declare(queue);

  @override
  Future<void> publish(String queue, String body) =>
      _broker.publish(queue, body);

  @override
  Future<List<ReceivedMessage>> receive(
    String queue, {
    required int max,
    required Duration visibility,
    required Duration wait,
  }) async {
    final receipt = await _broker.receive(
      queue,
      max: max,
      visibility: visibility,
      wait: wait,
    );
    if (receipt.isRegrouped) {
      _log.warning(
        'consumer group lost, created again',
        fields: {'queue': queue},
      );
    }
    if (receipt.dropped > 0) {
      _log.warning(
        'stream entries without a body, dropped',
        fields: {'queue': queue, 'count': receipt.dropped},
      );
    }
    return [
      for (final message in receipt.messages)
        ReceivedMessage(
          body: message.body,
          redeliveries: message.redeliveries,
          receipt: message.receipt,
        ),
    ];
  }

  @override
  Future<void> extend(
    String queue,
    ReceivedMessage message,
    Duration visibility,
  ) => _broker.extend(queue, message.receipt as String);

  @override
  Future<void> acknowledge(String queue, ReceivedMessage message) =>
      _broker.acknowledge(queue, message.receipt as String);

  @override
  Future<int?> waiting(String queue) => _broker.waiting(queue);

  @override
  Future<void> close() async => _broker.close();
}
