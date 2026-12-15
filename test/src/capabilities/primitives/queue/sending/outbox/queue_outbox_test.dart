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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/addressing/queue_keys.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/sending/delayed/valkey_delayed_jobs.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/sending/departure.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/sending/outbox/queue_outbox.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../../../support/clients.dart';
import '../../support/environment.dart';
import '../../support/jobs.dart';

const QueueKeys _keys = QueueKeys('');

const System _system = System.trusted('queue outbox test');

Future<int> _outboxRows() async {
  final rows = await Postgres.unscopedSql(
    _system,
    'SELECT count(*)::int AS rows FROM __queue_outbox__',
  );
  return rows.single.get(const Column<int>('rows'));
}

final class _Rollback implements Exception {
  const _Rollback();
}

final class _SlowBroker implements Broker {
  _SlowBroker(this.inner, this.pause);

  final MemoryBroker inner;
  final Duration pause;

  @override
  Future<void> publish(String queue, String body) async {
    await Future<void>.delayed(pause);
    await inner.publish(queue, body);
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _RefusingBroker implements Broker {
  _RefusingBroker(this.inner, {this.refuseDead = false});

  final MemoryBroker inner;
  final bool refuseDead;

  @override
  Future<void> publish(String queue, String body) async {
    final dead = queue.endsWith(QueueClient.deadSuffix);
    if (body.contains('refused') && (!dead || refuseDead)) {
      throw const FormatException('message refused by the broker');
    }
    await inner.publish(queue, body);
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<List<(int, bool)>> _outboxFailures() async {
  final rows = await Postgres.unscopedSql(
    _system,
    'SELECT failures, retry_at > now() AS held FROM __queue_outbox__',
  );
  return [
    for (final row in rows)
      (
        row.get(const Column<int>('failures')),
        row.get(const Column<bool>('held')),
      ),
  ];
}

void main() {
  late MemoryBroker broker;
  late QueueClient<Note> receipts;
  final handled = <String>[];

  setUp(() async {
    handled.clear();
    Models.register<Note>(Note.fromJson);
    await TestDatabase.open();
    await Valkey.open(valkeyTestUrl());
    await Valkey.client.command(['DEL', _keys.delayed, _keys.delayedIds]);
    broker = MemoryBroker();
    receipts = textQueue('receipts', (message) async {
      handled.add(message.data.text);
    });
    await QueueCapability.openWith(broker, queues: [receipts]);
    await Postgres.migrate();
  });
  tearDown(() async {
    await QueueCapability.reset();
    await Valkey.client.command(['DEL', _keys.delayed]);
    await Valkey.close();
    await TestDatabase.close();
    Migrations.reset();
  });

  test('journals no bypass for the statements of the relay itself', () async {
    final log = LogRecorder();
    Logger.configure(sink: log.call);
    addTearDown(Logger.reset);
    final outbox = QueueOutbox(
      Departure(broker, ValkeyDelayedJobs(Valkey.client, broker, _keys), _keys),
    );
    await outbox.relay();
    await outbox.relay();
    final bypasses = [
      for (final entry in log.entries)
        if (entry['message'] == 'owner filter bypassed') entry['origin'],
    ];
    expect(bypasses, isEmpty, reason: 'an empty relay turn wrote $bypasses');
  });

  test('holds a job pushed in a transaction until it commits', () async {
    await Postgres.transaction(() async {
      await receipts.push(const Note('order 1'));
      expect(broker.bodies('receipts'), isEmpty);
      expect(await _outboxRows(), 1);
    });
    expect(await QueueCapability.drain(), 1);
    expect(handled, ['order 1']);
    expect(await _outboxRows(), 0);
  });

  test('drops a job pushed in a transaction that rolls back', () async {
    await expectLater(
      Postgres.transaction(() async {
        await receipts.push(const Note('order 2'));
        throw const _Rollback();
      }),
      throwsA(isA<_Rollback>()),
    );
    expect(await _outboxRows(), 0);
    expect(await QueueCapability.drain(), 0);
    expect(handled, isEmpty);
  });

  test(
    'parks a delayed job of a transaction for what is left of its delay',
    () async {
      await Postgres.transaction(
        () => receipts.push(const Note('later'), delay: const Duration(hours: 1)),
      );
      await QueueCapability.drain();
      expect(handled, isEmpty);
      expect(broker.bodies('receipts'), isEmpty);
      expect(await Valkey.client.command(['ZCARD', _keys.delayed]), 1);
      expect(await _outboxRows(), 0);
    },
  );

  test('counts the delay of a job from its push, not from the start of its '
      'transaction', () async {
    await Postgres.transaction(() async {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      await receipts.push(
        const Note('late'),
        delay: const Duration(seconds: 1),
      );
    });
    final rows = await Postgres.unscopedSql(
      _system,
      'SELECT (EXTRACT(EPOCH FROM due_at - now()) * 1000)::int AS left_ms '
      'FROM __queue_outbox__',
    );
    expect(
      rows.single.get(const Column<int>('left_ms')),
      greaterThan(900),
      reason: 'the delay counted from the start of the transaction',
    );
  });

  test('cancels a job still waiting in the outbox', () async {
    late JobId<Note> id;
    await Postgres.transaction(() async {
      id = await receipts.push(const Note('order 3'));
    });
    expect(await receipts.cancel(id), isTrue);
    expect(await _outboxRows(), 0);
    expect(await QueueCapability.drain(), 0);
    expect(await receipts.cancel(id), isFalse);
  });

  test('cancels a delayed job waiting in Valkey', () async {
    final id = await receipts.push(
      const Note('later'),
      delay: const Duration(hours: 1),
    );
    expect(await receipts.cancel(id), isTrue);
    expect(await Valkey.client.command(['ZCARD', _keys.delayed]), 0);
  });

  test(
    'publishes each committed job once when four relays run together',
    () async {
      for (var index = 0; index < 250; index++) {
        await Postgres.transaction(
          () => receipts.push(Note('job $index')),
        );
      }
      final relays = [
        for (var index = 0; index < 4; index++)
          QueueOutbox(
            Departure(
              broker,
              ValkeyDelayedJobs(Valkey.client, broker, _keys),
              _keys,
            ),
          ),
      ];
      final counts = await Future.wait([
        for (final relay in relays) relay.relay(),
      ]);
      expect(counts.fold<int>(0, (sum, count) => sum + count), 250);
      expect(broker.bodies('receipts'), hasLength(250));
      expect(await _outboxRows(), 0);
    },
  );

  QueueOutbox outboxOn(Broker on) => QueueOutbox(
    Departure(on, ValkeyDelayedJobs(Valkey.client, on, _keys), _keys),
  );

  test(
    'sends the other jobs of a turn when one is refused, and holds it back',
    () async {
      await Postgres.transaction(() async {
        await receipts.push(const Note('refused'));
        await receipts.push(const Note('fine'));
      });
      final outbox = outboxOn(_RefusingBroker(broker));
      expect(await outbox.relay(), 1);
      expect(broker.bodies('receipts').single, contains('fine'));
      expect(await _outboxFailures(), [(1, true)]);
      expect(await outbox.relay(), 0, reason: 'the refused job was sent again');
      expect(await _outboxFailures(), [(1, true)]);
    },
  );

  test('buries a job refused once more after its last failure', () async {
    await Postgres.transaction(() => receipts.push(const Note('refused')));
    await Postgres.unscopedSql(
      _system,
      r'UPDATE __queue_outbox__ SET failures = $1::int',
      [QueueOutbox.maxFailures],
    );
    expect(await outboxOn(_RefusingBroker(broker)).relay(), 1);
    expect(broker.bodies('receipts'), isEmpty);
    expect(broker.bodies('receipts-dead').single, contains('refused'));
    expect(await _outboxRows(), 0);
  });

  test(
    'keeps a job the dead-letter queue refuses too, and throws its error',
    () async {
      await Postgres.transaction(() => receipts.push(const Note('refused')));
      await Postgres.unscopedSql(
        _system,
        r'UPDATE __queue_outbox__ SET failures = $1::int',
        [QueueOutbox.maxFailures],
      );
      await expectLater(
        outboxOn(_RefusingBroker(broker, refuseDead: true)).relay(),
        throwsFormatException,
      );
      expect(await _outboxFailures(), [(QueueOutbox.maxFailures + 1, true)]);
    },
  );

  test('keeps the row of a turn longer than its timeout, and throws', () async {
    await Postgres.transaction(() => receipts.push(const Note('slow')));
    final slow = _SlowBroker(broker, const Duration(milliseconds: 600));
    final outbox = QueueOutbox(
      Departure(slow, ValkeyDelayedJobs(Valkey.client, slow, _keys), _keys),
      turnTimeout: const Duration(milliseconds: 200),
    );
    await expectLater(outbox.relay(), throwsA(isA<TimeoutException>()));
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(
      await _outboxRows(),
      1,
      reason: 'the turn that timed out still committed its delete',
    );
  });

  test(
    'relays a job whose data holds a NUL character, and the jobs after it',
    () async {
      await Postgres.transaction(() async {
        await receipts.push(const Note('a\u0000b'));
        await receipts.push(const Note('order 4'));
      });
      expect(await QueueCapability.drain(), 2);
      expect(handled, unorderedEquals(['a\u0000b', 'order 4']));
      expect(await _outboxRows(), 0);
    },
  );

  test(
    'cancels a job of the outbox next to one whose data holds a NUL '
    'character',
    () async {
      late JobId<Note> id;
      await Postgres.transaction(() async {
        await receipts.push(const Note('\u0000'));
        id = await receipts.push(const Note('order 5'));
      });
      expect(await receipts.cancel(id), isTrue);
      expect(await _outboxRows(), 1);
    },
  );

  test(
    'relays the other jobs past a row whose body is not a job, then buries '
    'it',
    () async {
      await Postgres.unscopedSql(
        _system,
        'INSERT INTO __queue_outbox__ (queue, body, due_at) '
        "VALUES ('receipts', 'not a job', now())",
      );
      await Postgres.transaction(() => receipts.push(const Note('order 6')));
      expect(await outboxOn(broker).relay(), 1);
      expect(handled, isEmpty);
      expect(broker.bodies('receipts').single, contains('order 6'));
      expect(await _outboxFailures(), [(1, true)]);
      await Postgres.unscopedSql(
        _system,
        r'UPDATE __queue_outbox__ SET failures = $1::int, retry_at = NULL',
        [QueueOutbox.maxFailures],
      );
      expect(await outboxOn(broker).relay(), 1);
      expect(broker.bodies('receipts-dead'), ['not a job']);
      expect(await _outboxRows(), 0);
    },
  );
}
