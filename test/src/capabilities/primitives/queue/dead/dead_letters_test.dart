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
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/job/envelope.dart';
import 'package:fiber_scribe_backend/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../../support/clients.dart';
import '../support/environment.dart';
import '../support/jobs.dart';

const QueueKeys _keys = QueueKeys('');

String _dead(String id, String text, {int attempt = 6}) =>
    Envelope(id: id, data: {'text': text}, attempt: attempt).encode();

void _deadLetterSuite(String description, Broker Function() create) {
  group('$description:', () {
    late Broker broker;
    late QueueClient<Note> emails;
    late String name;

    setUp(() async {
      Models.register<Note>(Note.fromJson);
      await Valkey.open(valkeyTestUrl());
      broker = create();
      name = 'emails-${Identifier.next().substring(20).toLowerCase()}';
      emails = textQueue(name, (message) async {});
      await QueueCapability.openWith(broker, queues: [emails]);
    });
    tearDown(() async {
      await QueueCapability.reset();
      await Valkey.client.command(['DEL', _keys.delayed]);
      await Valkey.close();
    });

    Future<List<String>> waiting(String queue) async {
      final messages = await broker.receive(
        queue,
        max: 10,
        visibility: const Duration(seconds: 30),
        wait: Duration.zero,
      );
      return [for (final message in messages) message.body];
    }

    test(
      'hands out a dead job read as its model, and retries it from the first attempt',
      () async {
        await broker.publish(emails.deadLetterName, _dead('job-1', 'welcome'));
        final dead = (await emails.deadLetters.take()).single;
        expect(
          (dead.id, dead.data?.text, dead.attempt),
          ('job-1', 'welcome', 6),
        );
        await dead.retry();
        final again = Envelope.decode((await waiting(name)).single);
        expect((again.id, again.attempt), ('job-1', 1));
        expect(await emails.deadLetters.take(), isEmpty);
      },
    );

    test('drops a discarded job for good', () async {
      await broker.publish(emails.deadLetterName, _dead('job-2', 'old'));
      await (await emails.deadLetters.take()).single.discard();
      expect(await emails.deadLetters.retryAll(), 0);
      expect(await waiting(name), isEmpty);
    });

    test('hands a job left alone out again once its hold runs out', () async {
      await broker.publish(emails.deadLetterName, _dead('job-3', 'later'));
      const hold = Duration(milliseconds: 300);
      expect(await emails.deadLetters.take(hold: hold), hasLength(1));
      expect(await emails.deadLetters.take(hold: hold), isEmpty);
      await Future<void>.delayed(hold * 2);
      expect(await emails.deadLetters.take(hold: hold), hasLength(1));
    });

    test('retries every readable job, and leaves one it cannot read', () async {
      for (var index = 0; index < 12; index++) {
        await broker.publish(emails.deadLetterName, _dead('job-$index', 'n'));
      }
      await broker.publish(emails.deadLetterName, 'not an envelope');
      expect(await emails.deadLetters.retryAll(), 12);
      expect(await waiting(name), hasLength(10));
      expect(await emails.deadLetters.count(), 1);
    });

    test('refuses to retry a job it cannot read, and purges it', () async {
      await broker.publish(emails.deadLetterName, 'not an envelope');
      final dead = (await emails.deadLetters.take()).single;
      expect((dead.id, dead.data, dead.body), (null, null, 'not an envelope'));
      expect(dead.retry, throwsStateError);
    });

    test('purges every dead job', () async {
      for (var index = 0; index < 3; index++) {
        await broker.publish(emails.deadLetterName, _dead('job-$index', 'n'));
      }
      expect(await emails.deadLetters.purge(), 3);
      expect(await emails.deadLetters.take(), isEmpty);
    });

    test('refuses to take more than SQS hands out at once', () {
      expect(() => emails.deadLetters.take(max: 11), throwsArgumentError);
      expect(() => emails.deadLetters.take(max: 0), throwsArgumentError);
    });
  });
}

final class _DyingAtOnceBroker implements Broker {
  _DyingAtOnceBroker(this.inner);

  final MemoryBroker inner;

  @override
  Future<void> publish(String queue, String body) => inner.publish(
    queue.endsWith(QueueClient.deadSuffix) ? queue : '$queue${QueueClient.deadSuffix}',
    body,
  );

  @override
  Future<void> declare(String queue) => inner.declare(queue);

  @override
  Future<List<ReceivedMessage>> receive(
    String queue, {
    required int max,
    required Duration visibility,
    required Duration wait,
  }) => inner.receive(queue, max: max, visibility: visibility, wait: wait);

  @override
  Future<void> extend(
    String queue,
    ReceivedMessage message,
    Duration visibility,
  ) => inner.extend(queue, message, visibility);

  @override
  Future<void> acknowledge(String queue, ReceivedMessage message) => inner.acknowledge(queue, message);

  @override
  Future<int?> waiting(String queue) => inner.waiting(queue);

  @override
  Future<void> close() => inner.close();
}

void main() {
  _deadLetterSuite('MemoryBroker', MemoryBroker.new);

  test('retries a job that dies again at once only once per call', () async {
    Models.register<Note>(Note.fromJson);
    await Valkey.open(valkeyTestUrl());
    addTearDown(() async {
      await QueueCapability.reset();
      await Valkey.close();
    });
    final broker = _DyingAtOnceBroker(MemoryBroker());
    final emails = textQueue('emails-bouncing', (message) async {});
    await QueueCapability.openWith(broker, queues: [emails]);
    await broker.publish(emails.deadLetterName, _dead('job-1', 'welcome'));
    final retried = await emails.deadLetters.retryAll().timeout(
      const Duration(seconds: 5),
      onTimeout: () => -1,
    );
    expect(retried, 1, reason: 'retryAll went round the same job for ever');
  });
  _deadLetterSuite(
    'ValkeyBroker',
    () => ValkeyBroker(ValkeyUrl.parse(valkeyTestUrl())),
  );
}
