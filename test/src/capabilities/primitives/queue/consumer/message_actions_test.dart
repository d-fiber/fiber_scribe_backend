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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/addressing/queue_keys.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/consumer/message_actions.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/declaration/queue_name.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/job/envelope.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/sending/delayed/valkey_delayed_jobs.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../../support/clients.dart';
import '../support/environment.dart';

const QueueKeys _keys = QueueKeys('');

final class _BrokenBroker implements Broker {
  @override
  Future<void> acknowledge(String queue, ReceivedMessage message) async =>
      throw StateError('the broker client is closed');

  @override
  Future<void> publish(String queue, String body) async => throw StateError('the broker client is closed');

  @override
  Future<void> declare(String queue) async {}

  @override
  Future<List<ReceivedMessage>> receive(
    String queue, {
    required int max,
    required Duration visibility,
    required Duration wait,
  }) async => const [];

  @override
  Future<void> extend(
    String queue,
    ReceivedMessage message,
    Duration visibility,
  ) async {}

  @override
  Future<int?> waiting(String queue) async => 0;

  @override
  Future<void> close() async {}
}

const _message = ReceivedMessage(body: '{}', redeliveries: 0, receipt: 'r1');

void main() {
  late LogRecorder log;
  late MessageActions actions;

  setUp(() async {
    log = LogRecorder();
    Logger.configure(sink: log.call);
    await Valkey.open(valkeyTestUrl());
    final broker = _BrokenBroker();
    actions = MessageActions(
      QueueName('emails'),
      broker,
      ValkeyDelayedJobs(Valkey.client, broker, _keys),
    );
  });

  tearDown(() async {
    await Valkey.close();
    Logger.reset();
  });

  test(
    'never throws when the broker throws an Error, and logs it as one',
    () async {
      await actions.acknowledge(_message);
      await actions.bury(_message, 'gave up');
      await actions.release(_message);
      final failures = [
        for (final entry in log.entries)
          if (entry['severity'] == 'ERROR' && '${entry['error']}'.contains('closed')) entry['message'],
      ];
      expect(failures, hasLength(3), reason: '$failures');
    },
  );

  test(
    'hands back a message received while stopping with the deliveries it had',
    () async {
      final memory = MemoryBroker();
      await memory.declare('emails');
      final released = MessageActions(
        QueueName('emails'),
        memory,
        ValkeyDelayedJobs(Valkey.client, memory, _keys),
      );
      await memory.publish(
        'emails',
        const Envelope(id: 'job-1', data: {'to': 'x'}, attempt: 1).encode(),
      );
      await memory.receive(
        'emails',
        max: 1,
        visibility: Duration.zero,
        wait: Duration.zero,
      );
      final again = await memory.receive(
        'emails',
        max: 1,
        visibility: const Duration(minutes: 1),
        wait: Duration.zero,
      );
      expect(again.single.redeliveries, 1);
      await released.release(again.single);
      final body = Envelope.decode(memory.bodies('emails').single);
      expect(body.id, 'job-1');
      expect(
        body.attempt,
        2,
        reason: 'the delivery an instance left unacknowledged was forgotten',
      );
    },
  );
}
