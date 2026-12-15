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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

import 'support/jobs.dart';

Future<void> _ignore(QueueMessage<Note> message) async {}

void main() {
  group('QueueClient', () {
    test('refuses a name the three brokers would not all accept', () {
      for (final name in [
        'ab',
        'Orders',
        '1orders',
        'orders_x',
        'orders-dead',
        'a' * 59,
      ]) {
        expect(
          () => textQueue(name, _ignore),
          throwsArgumentError,
          reason: name,
        );
      }
      expect(textQueue('orders-v2', _ignore).name, 'orders-v2');
    });

    test('refuses a handler time beyond an hour', () {
      expect(
        () => textQueue(
          'slow-jobs',
          _ignore,
          processingTimeout: const Duration(minutes: 61),
        ),
        throwsArgumentError,
      );
      expect(
        textQueue(
          'long-jobs',
          _ignore,
          processingTimeout: const Duration(minutes: 30),
        ).name,
        'long-jobs',
      );
    });

    test('refuses a batch larger than SQS hands out', () {
      expect(
        () => (QueueClientBuilder<Note>(
          'big-batches',
        )..handleBatch((_) async {})).batchSize(11),
        throwsArgumentError,
      );
    });

    test('doubles the retry delay up to its maximum, never above it', () {
      final queue = QueueClientBuilder<Note>('backoff-jobs')
        ..handle(_ignore)
        ..backoff(const Duration(seconds: 1), max: const Duration(seconds: 10));
      for (var round = 0; round < 50; round++) {
        expect(
          queue.retryDelay(1).inMilliseconds,
          inInclusiveRange(500, 1000),
        );
        expect(
          queue.retryDelay(3).inMilliseconds,
          inInclusiveRange(2000, 4000),
        );
        expect(
          queue.retryDelay(40).inMilliseconds,
          inInclusiveRange(5000, 10000),
        );
      }
    });

    test('refuses a job larger than the smallest broker accepts', () {
      final queue = textQueue('large-jobs', _ignore);
      expect(
        () => queue.push(Note('x' * QueueClient.maxMessageBytes)),
        throwsArgumentError,
      );
    });

    test('refuses a setting written twice', () {
      final queue = textQueue('twice-jobs', _ignore);
      expect(() => queue.retries(1), throwsA(isA<DuplicateDeclarationError>()));
    });

    test('refuses a batch size on a queue that runs jobs one by one', () {
      expect(
        () => (QueueClientBuilder<Note>(
          'single-jobs',
        )..handle(_ignore)).batchSize(3),
        throwsStateError,
      );
    });

    test('refuses a handler one by one after a batch size', () {
      expect(
        () => QueueClientBuilder<Note>('sized-jobs')
          ..batchSize(3)
          ..handle(_ignore),
        throwsStateError,
      );
    });

    test('hands a batched handler the size given before it', () {
      final queue = QueueClientBuilder<Note>('batched-jobs')
        ..batchSize(3)
        ..handleBatch((messages) async {});
      expect(queue.handler.size, 3);
    });

    test('refuses a second handler', () {
      expect(
        () => QueueClientBuilder<Note>('handled-twice')
          ..handle(_ignore)
          ..handleBatch((messages) async {}),
        throwsA(isA<DuplicateDeclarationError>()),
      );
    });

    test('refuses at open a queue without a handler', () async {
      Models.register<Note>(Note.fromJson);
      await expectLater(
        QueueCapability.openWith(
          MemoryBroker(),
          queues: [QueueClientBuilder<Note>('idle-jobs')],
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('..handle(...)'),
          ),
        ),
      );
    });

    test('refuses a negative retry count and a backoff above its maximum', () {
      final queue = QueueClientBuilder<Note>('bounded-settings')..handle(_ignore);
      expect(() => queue.retries(-1), throwsArgumentError);
      expect(() => queue.concurrency(0), throwsArgumentError);
      expect(
        () => queue.backoff(
          const Duration(minutes: 2),
          max: const Duration(minutes: 1),
        ),
        throwsArgumentError,
      );
    });

    test('refuses to push to a queue that was not opened', () {
      expect(
        () => textQueue('lost-jobs', _ignore).push(const Note('job')),
        throwsA(isA<BindingError>()),
      );
    });
  });
}
