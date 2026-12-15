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
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/sending/delayed/postgres_delayed_jobs.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/sending/departure.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/sending/gate/job_gate.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/sending/outbox/queue_outbox.dart';
import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/sending/outgoing_job.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../../../support/clients.dart';
import '../../support/environment.dart';
import '../../support/jobs.dart';

const QueueKeys _keys = QueueKeys('');

final class _Rollback implements Exception {
  const _Rollback();
}

final class _FlakyBroker implements Broker {
  _FlakyBroker(this.inner);

  final MemoryBroker inner;
  int failures = 0;

  @override
  Future<void> publish(String queue, String body) async {
    if (failures > 0) {
      failures--;
      throw const FormatException('broker down');
    }
    await inner.publish(queue, body);
  }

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

Future<void> _clearValkey() async {
  for (final pattern in ['q:unique:*', '{${_keys.delayed}}:*']) {
    final keys = await Valkey.client.command(['KEYS', pattern]);
    for (final key in (keys as List<Object?>?) ?? const <Object?>[]) {
      await Valkey.client.command(['DEL', '$key']);
    }
  }
  await Valkey.client.command(['DEL', _keys.delayed]);
}

void main() {
  late MemoryBroker broker;
  final handled = <String>[];

  Future<void> open(QueueClient<Note> queue) async {
    await QueueCapability.openWith(broker, queues: [queue]);
    await Postgres.migrate();
  }

  Future<void> drainUntil(bool Function() done) async {
    for (var round = 0; round < 50 && !done(); round++) {
      await QueueCapability.drain();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  setUp(() async {
    handled.clear();
    Models.register<Note>(Note.fromJson);
    await TestDatabase.open();
    await Valkey.open(valkeyTestUrl());
    await _clearValkey();
    broker = MemoryBroker();
  });
  tearDown(() async {
    await QueueCapability.reset();
    await _clearValkey();
    await Valkey.close();
    await TestDatabase.close();
    Migrations.reset();
  });

  QueueClientBuilder<Note> notes(String name) => textQueue(name, (message) async => handled.add(message.data.text));

  test(
    'lets one job per key through, and the key again once it expires',
    () async {
      final queue = notes('unique-jobs')..unique((job) => job.text, within: const Duration(milliseconds: 400));
      await open(queue);
      await queue.push(const Note('account 1'));
      await queue.push(const Note('account 1'));
      await queue.push(const Note('account 2'));
      expect(broker.bodies('unique-jobs'), hasLength(2));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await queue.push(const Note('account 1'));
      expect(broker.bodies('unique-jobs'), hasLength(3));
    },
  );

  test('takes no key for a job of a transaction that rolls back', () async {
    final queue = notes('unique-rolled')..unique((job) => job.text, within: const Duration(hours: 1));
    await open(queue);
    await expectLater(
      Postgres.transaction(() async {
        await queue.push(const Note('account 1'));
        throw const _Rollback();
      }),
      throwsA(isA<_Rollback>()),
    );
    await queue.push(const Note('account 1'));
    expect(broker.bodies('unique-rolled'), hasLength(1));
  });

  test('takes the key of a job of a transaction once it commits', () async {
    final queue = notes('unique-committed')..unique((job) => job.text, within: const Duration(hours: 1));
    await open(queue);
    await Postgres.transaction(() => queue.push(const Note('account 1')));
    await QueueCapability.drain();
    await queue.push(const Note('account 1'));
    expect(handled, ['account 1']);
    expect(broker.bodies('unique-committed'), isEmpty);
  });

  test('runs a burst of debounced jobs once, with the last data', () async {
    final queue = notes('search-index')
      ..debounce(
        (job) => job.text.split(' ').first,
        quiet: const Duration(milliseconds: 300),
      );
    await open(queue);
    for (final edit in ['doc edit 1', 'doc edit 2', 'doc edit 3']) {
      await queue.push(Note(edit));
    }
    await QueueCapability.drain();
    expect(handled, isEmpty, reason: 'nothing runs before the quiet');
    await drainUntil(() => handled.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await QueueCapability.drain();
    expect(handled, ['doc edit 3']);
  });

  test('refuses a delay on a debounced queue', () async {
    final queue = notes('debounced-delay')..debounce((job) => job.text, quiet: const Duration(seconds: 1));
    await open(queue);
    expect(
      () => queue.push(const Note('x'), delay: const Duration(seconds: 2)),
      throwsArgumentError,
    );
  });

  test(
    'refuses an empty key and one longer than the most a gate takes',
    () async {
      final queue = notes('long-keys')..unique((job) => job.text, within: const Duration(seconds: 1));
      await open(queue);
      expect(() => queue.push(const Note('')), throwsArgumentError);
      expect(
        () => queue.push(Note('k' * (JobGate.maxKeyLength + 1))),
        throwsArgumentError,
      );
    },
  );

  test(
    'refuses a key holding a NUL character, in a transaction or not',
    () async {
      final queue = notes('nul-keys')..unique((job) => job.text, within: const Duration(seconds: 1));
      await open(queue);
      expect(() => queue.push(const Note('a\u0000b')), throwsArgumentError);
      await expectLater(
        Postgres.transaction(() => queue.push(const Note('a\u0000b'))),
        throwsArgumentError,
      );
      expect(broker.bodies('nul-keys'), isEmpty);
    },
  );

  test('writes a gate as JSON and reads it back', () {
    for (final gate in [
      const UniqueGate('account 1', Duration(minutes: 5)),
      const DebounceGate('doc 1', Duration(seconds: 3)),
    ]) {
      final read = JobGate.fromJson(gate.toJson());
      expect(read.runtimeType, gate.runtimeType);
      expect((read.key, read.span), (gate.key, gate.span));
    }
    expect(() => JobGate.fromJson(const {'other': 1}), throwsFormatException);
  });

  test('frees the key of a job whose departure failed', () async {
    final flaky = _FlakyBroker(MemoryBroker())..failures = 1;
    final queue = notes('unique-failed')..unique((job) => job.text, within: const Duration(hours: 1));
    await QueueCapability.openWith(flaky, queues: [queue]);
    await Postgres.migrate();
    await expectLater(
      queue.push(const Note('account 1')),
      throwsFormatException,
    );
    await queue.push(const Note('account 1'));
    expect(
      flaky.inner.bodies('unique-failed'),
      hasLength(1),
      reason: 'the retry of a failed push was dropped as a duplicate',
    );
  });

  test(
    'lets a job through again under the key it took, and drops another',
    () async {
      const gate = UniqueGate('account 1', Duration(hours: 1));
      final departure = Departure(broker, PostgresDelayedJobs(broker), _keys);
      OutgoingJob job(String id) => OutgoingJob(
        id,
        Envelope(
          id: id,
          data: const {'text': 'account 1'},
          attempt: 1,
        ).encode(),
        gate,
      );
      await broker.declare('unique-again');
      await departure.send('unique-again', job('job-1'), Duration.zero);
      await departure.send('unique-again', job('job-1'), Duration.zero);
      await departure.send('unique-again', job('job-2'), Duration.zero);
      expect(
        broker.bodies('unique-again'),
        hasLength(2),
        reason: 'a job sent again by a relay turn that rolled back was dropped',
      );
    },
  );

  test(
    'parks a unique delayed job of a transaction again after a relay turn '
    'that rolled back',
    () async {
      const system = System.trusted('job gate test');
      Future<int> rows(String table) async => (await Postgres.unscopedSql(
        system,
        'SELECT count(*)::int AS n FROM $table',
      )).single.get(const Column<int>('n'));
      final queue = notes('unique-later')..unique((job) => job.text, within: const Duration(hours: 2));
      await QueueCapability.openWith(broker, queues: [queue], durable: true);
      await Postgres.migrate();
      await Postgres.transaction(
        () => queue.push(
          const Note('account 1'),
          delay: const Duration(hours: 1),
        ),
      );
      final outbox = QueueOutbox(
        Departure(broker, PostgresDelayedJobs(broker), _keys),
      );
      await expectLater(
        Postgres.transaction(() async {
          expect(await outbox.relay(), 1);
          throw const _Rollback();
        }),
        throwsA(isA<_Rollback>()),
      );
      expect(await rows('__queue_outbox__'), 1);
      expect(await rows('__queue_delayed__'), 0);
      expect(await outbox.relay(), 1);
      expect(await rows('__queue_outbox__'), 0);
      expect(
        await rows('__queue_delayed__'),
        1,
        reason: 'the job was dropped as a duplicate of the rolled back turn',
      );
    },
  );

  test('refuses a second gate on one queue', () {
    final queue = notes('two-gates')..unique((job) => job.text, within: const Duration(seconds: 1));
    expect(
      () => queue.debounce((job) => job.text, quiet: const Duration(seconds: 1)),
      throwsA(isA<DuplicateDeclarationError>()),
    );
  });
}
