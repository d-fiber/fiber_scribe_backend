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

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/primitives/queue/addressing/queue_keys.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/envelope.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/delayed/postgres_delayed_jobs.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/outbox/queue_migrations.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../../../support/clients.dart';
import '../../support/environment.dart';
import '../../support/jobs.dart';

const QueueKeys _keys = QueueKeys('');

const System _system = System.trusted('postgres delayed jobs test');

String _job(String id) => Envelope(id: id, data: const {}, attempt: 1).encode();

Future<List<String>> _waitingIds() async {
  final rows = await Postgres.unscopedSql(
    _system,
    'SELECT job_id FROM __queue_delayed__ ORDER BY id',
  );
  return [for (final row in rows) row.get(const Column<String>('job_id'))];
}

Future<int> _parkedInValkey() async =>
    await Valkey.client.command(['ZCARD', _keys.delayed]) as int? ?? 0;

final class _FailingBroker implements Broker {
  @override
  Future<void> publish(String queue, String body) async =>
      throw const FormatException('broker down');

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _QueueGoneBroker implements Broker {
  _QueueGoneBroker(this.inner);

  final MemoryBroker inner;

  @override
  Future<void> publish(String queue, String body) async {
    if (!queue.endsWith(QueueClient.deadSuffix)) {
      throw const FormatException('queue does not exist');
    }
    await inner.publish(queue, body);
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<List<(int, int)>> _failuresAndWait() async {
  final rows = await Postgres.unscopedSql(
    _system,
    'SELECT failures, '
    'floor(EXTRACT(EPOCH FROM due_at - now()))::int AS wait '
    'FROM __queue_delayed__',
  );
  return [
    for (final row in rows)
      (
        row.get(const Column<int>('failures')),
        row.get(const Column<int>('wait')),
      ),
  ];
}

Future<void> _makeDue({int? failures}) async {
  await Postgres.unscopedSql(
    _system,
    'UPDATE __queue_delayed__ SET due_at = now() '
    '${failures == null ? '' : ', failures = $failures'}',
  );
}

final class _BurstDuringPublish implements Broker {
  _BurstDuringPublish(this.inner);

  final MemoryBroker inner;
  late PostgresDelayedJobs delayed;

  @override
  Future<void> publish(String queue, String body) async {
    await delayed.debounce(
      queue,
      'doc',
      _job('newer'),
      const Duration(hours: 1),
    );
    await inner.publish(queue, body);
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() async {
    await TestDatabase.open();
    Migrations.register('queue', queueMigrations);
    await Postgres.migrate();
    await Valkey.open(valkeyTestUrl());
  });
  tearDownAll(() async {
    await Valkey.close();
    await TestDatabase.close();
    Migrations.reset();
  });
  setUp(() async {
    await Postgres.unscopedSql(_system, 'DELETE FROM __queue_delayed__');
    await Valkey.client.command(['DEL', _keys.delayed, _keys.delayedIds]);
  });

  group('PostgresDelayedJobs', () {
    late MemoryBroker broker;
    late PostgresDelayedJobs delayed;
    const queue = 'reminders';

    setUp(() async {
      broker = MemoryBroker();
      await broker.declare(queue);
      delayed = PostgresDelayedJobs(broker);
    });

    test('publishes a job once it is due, not before', () async {
      await delayed.park(
        queue,
        _job('later'),
        const Duration(milliseconds: 300),
      );
      expect(await delayed.promote(), 0);
      expect(broker.bodies(queue), isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(await delayed.promote(), 1);
      expect(broker.bodies(queue), [_job('later')]);
      expect(await _waitingIds(), isEmpty);
    });

    test(
      'publishes a due job once when two instances promote together',
      () async {
        for (var index = 0; index < 150; index++) {
          await delayed.park(queue, _job('job $index'), Duration.zero);
        }
        final other = PostgresDelayedJobs(broker);
        final counts = await Future.wait([delayed.promote(), other.promote()]);
        expect(counts[0] + counts[1], 150);
        expect(broker.bodies(queue), hasLength(150));
        expect(broker.bodies(queue).toSet(), hasLength(150));
      },
    );

    test(
      'keeps a job it failed to publish, hidden until the lease ends',
      () async {
        final failing = PostgresDelayedJobs(_FailingBroker());
        await failing.park(queue, _job('kept'), Duration.zero);
        expect(await failing.promote(), 0);
        expect(await _waitingIds(), ['kept']);
        expect(await delayed.promote(), 0, reason: 'the lease hides it');
      },
    );

    test('waits longer after each failed publish of a job', () async {
      final failing = PostgresDelayedJobs(_FailingBroker());
      await failing.park(queue, _job('kept'), Duration.zero);
      await failing.promote();
      final [(firstCount, firstWait)] = await _failuresAndWait();
      expect(firstCount, 1);
      expect(firstWait, inInclusiveRange(28, 30));
      await _makeDue();
      await failing.promote();
      final [(secondCount, secondWait)] = await _failuresAndWait();
      expect(secondCount, 2);
      expect(secondWait, inInclusiveRange(58, 60));
    });

    test(
      'buries a job that failed too many times once the dead-letter queue '
      'takes it',
      () async {
        await broker.declare('$queue${QueueClient.deadSuffix}');
        final gone = PostgresDelayedJobs(_QueueGoneBroker(broker));
        await gone.park(queue, _job('stuck'), Duration.zero);
        await _makeDue(failures: PostgresDelayedJobs.maxFailures - 1);
        await gone.promote();
        expect(await _waitingIds(), ['stuck'], reason: 'buried too early');
        await _makeDue();
        await gone.promote();
        expect(await _waitingIds(), isEmpty);
        expect(broker.bodies('$queue${QueueClient.deadSuffix}'), hasLength(1));
      },
    );

    test(
      'keeps a job that failed too many times when the dead-letter queue '
      'refuses it too',
      () async {
        final failing = PostgresDelayedJobs(_FailingBroker());
        await failing.park(queue, _job('kept'), Duration.zero);
        await _makeDue(failures: PostgresDelayedJobs.maxFailures);
        await failing.promote();
        final [(count, wait)] = await _failuresAndWait();
        expect(count, PostgresDelayedJobs.maxFailures + 1);
        expect(wait, inInclusiveRange(3598, 3600));
      },
    );

    test('cancels a waiting job by its identifier, once', () async {
      await delayed.park(queue, _job('reminder'), const Duration(hours: 1));
      await delayed.park(queue, _job('other'), const Duration(hours: 1));
      expect(await delayed.cancel('reminder'), isTrue);
      expect(await delayed.cancel('reminder'), isFalse);
      expect(await delayed.cancel('never parked'), isFalse);
      expect(await _waitingIds(), ['other']);
    });

    test('keeps one row per debounce key, carrying the last push', () async {
      for (final id in ['first', 'second', 'third']) {
        await delayed.debounce(
          queue,
          'doc',
          _job(id),
          const Duration(hours: 1),
        );
      }
      await delayed.debounce(
        queue,
        'other',
        _job('apart'),
        const Duration(hours: 1),
      );
      expect(await _waitingIds(), unorderedEquals(['third', 'apart']));
      expect(await delayed.cancel('first'), isFalse);
      expect(await delayed.cancel('third'), isTrue);
    });

    test('keeps the job a debounce wrote while the previous one was being '
        'published', () async {
      final burst = _BurstDuringPublish(broker);
      final publishing = PostgresDelayedJobs(burst);
      burst.delayed = publishing;
      await publishing.debounce(queue, 'doc', _job('older'), Duration.zero);
      expect(await publishing.promote(), 1);
      expect(broker.bodies(queue), [_job('older')]);
      expect(await _waitingIds(), ['newer']);
    });

    test(
      'writes a job parked inside a transaction only once it commits',
      () async {
        await expectLater(
          Postgres.transaction(() async {
            await delayed.park(queue, _job('rolled back'), Duration.zero);
            throw const FormatException('roll back');
          }),
          throwsA(isA<FormatException>()),
        );
        expect(await _waitingIds(), isEmpty);
      },
    );
  });

  group('durable queues', () {
    final handled = <String>[];
    late QueueClient<Note> reminders;

    QueueClient<Note> remindersQueue() =>
        textQueue('reminders', (message) async {
          handled.add('${message.data.text} ${message.attempt}');
        });

    setUp(() async {
      handled.clear();
      Models.register<Note>(Note.fromJson);
      reminders = remindersQueue();
      await QueueCapability.openWith(
        MemoryBroker(),
        queues: [reminders],
        durable: true,
      );
    });
    tearDown(QueueCapability.reset);

    test('keeps a delayed job across a restart on an empty Valkey and '
        'broker', () async {
      await reminders.push(
        const Note('renew'),
        delay: const Duration(milliseconds: 300),
      );
      expect(await _parkedInValkey(), 0);
      await QueueCapability.reset();
      await Valkey.client.command(['DEL', _keys.delayed, _keys.delayedIds]);
      reminders = remindersQueue();
      await QueueCapability.openWith(
        MemoryBroker(),
        queues: [reminders],
        durable: true,
      );
      expect(await QueueCapability.drain(), 0);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(await QueueCapability.drain(), 1);
      expect(handled, ['renew 1']);
    });

    test('runs a burst of debounced pushes once, with the last data', () async {
      await QueueCapability.reset();
      final indexing = QueueClientBuilder<Note>('indexing')
        ..handle((message) async => handled.add(message.data.text))
        ..debounce(
          (job) => 'doc',
          quiet: const Duration(milliseconds: 300),
        );
      await QueueCapability.openWith(
        MemoryBroker(),
        queues: [indexing],
        durable: true,
      );
      for (final text in ['one', 'two', 'three']) {
        await indexing.push(Note(text));
      }
      expect(await _waitingIds(), hasLength(1));
      expect(await _parkedInValkey(), 0);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(await QueueCapability.drain(), 1);
      expect(handled, ['three']);
    });

    test('moves a delayed job pushed in a transaction from the outbox to '
        'the table', () async {
      late JobId<Note> id;
      await Postgres.transaction(() async {
        id = await reminders.push(
          const Note('later'),
          delay: const Duration(hours: 1),
        );
      });
      await QueueCapability.drain();
      final outbox = await Postgres.unscopedSql(
        _system,
        'SELECT count(*)::int AS rows FROM __queue_outbox__',
      );
      expect(outbox.single.get(const Column<int>('rows')), 0);
      expect(await _waitingIds(), [id.value]);
      expect(await _parkedInValkey(), 0);
      expect(await reminders.cancel(id), isTrue);
    });

    test('parks the retry of a failed job in the table', () async {
      await QueueCapability.reset();
      final failing = QueueClientBuilder<Note>('failing')
        ..handle((message) async => throw const FormatException('down'))
        ..backoff(const Duration(hours: 1), max: const Duration(hours: 1));
      await QueueCapability.openWith(
        MemoryBroker(),
        queues: [failing],
        durable: true,
      );
      final id = await failing.push(const Note('flaky'));
      expect(await QueueCapability.drain(), 1);
      expect(await _waitingIds(), [id.value]);
      expect(await _parkedInValkey(), 0);
    });
  });
}
