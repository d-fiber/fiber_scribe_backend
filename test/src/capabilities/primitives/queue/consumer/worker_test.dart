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
import 'dart:convert';
import 'dart:io';

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/primitives/queue/addressing/queue_keys.dart';
import 'package:scribe/src/capabilities/primitives/queue/consumer/worker.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/envelope.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/delayed/valkey_delayed_jobs.dart';
import 'package:scribe/src/capabilities/shared/job_seal.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../../support/clients.dart';
import '../support/environment.dart';
import '../support/jobs.dart';

const QueueKeys _keys = QueueKeys('');

final JobSeal _newerSeal = JobSeal.parse(
  'k2:${base64.encode(List.filled(32, 2))}',
);

final JobSeal _olderSeal = JobSeal.parse(
  'k1:${base64.encode(List.filled(32, 1))}',
);

final class _Secret extends JsonModel {
  const _Secret(this.text);

  _Secret.fromJson(Map<String, Object?> json)
    : text = _olderSeal.openJson(json, 'secrets')['text']! as String;

  final String text;

  @override
  Map<String, Object?> toJson() =>
      _newerSeal.sealJson({'text': text}, 'secrets');
}

final class _Unprintable implements Exception {
  const _Unprintable();

  @override
  String toString() => throw StateError('no text for this error');
}

final class _ImpatientBroker implements Broker {
  _ImpatientBroker(this.inner);

  final MemoryBroker inner;

  @override
  Future<List<ReceivedMessage>> receive(
    String queue, {
    required int max,
    required Duration visibility,
    required Duration wait,
  }) => inner.receive(
    queue,
    max: max,
    visibility: visibility,
    wait: Duration.zero,
  );

  @override
  Future<void> declare(String queue) => inner.declare(queue);

  @override
  Future<void> publish(String queue, String body) => inner.publish(queue, body);

  @override
  Future<void> extend(
    String queue,
    ReceivedMessage message,
    Duration visibility,
  ) => inner.extend(queue, message, visibility);

  @override
  Future<void> acknowledge(String queue, ReceivedMessage message) =>
      inner.acknowledge(queue, message);

  @override
  Future<int?> waiting(String queue) => inner.waiting(queue);

  @override
  Future<void> close() => inner.close();
}

final class _AckLosingBroker implements Broker {
  _AckLosingBroker(this.inner);

  final MemoryBroker inner;
  int losses = 1;

  @override
  Future<void> acknowledge(String queue, ReceivedMessage message) async {
    if (losses > 0) {
      losses--;
      throw const SocketException('connection reset before the ack');
    }
    await inner.acknowledge(queue, message);
  }

  @override
  Future<void> declare(String queue) => inner.declare(queue);

  @override
  Future<void> publish(String queue, String body) => inner.publish(queue, body);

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
  Future<int?> waiting(String queue) => inner.waiting(queue);

  @override
  Future<void> close() => inner.close();
}

void main() {
  late MemoryBroker broker;

  setUp(() async {
    Models.register<Note>(Note.fromJson);
    await TestDatabase.open();
    await Valkey.open(valkeyTestUrl());
    await Valkey.client.command(['DEL', _keys.delayed]);
    broker = MemoryBroker();
  });
  tearDown(() async {
    await QueueCapability.reset();
    await Valkey.client.command(['DEL', _keys.delayed]);
    await Valkey.close();
    await TestDatabase.close();
    Migrations.reset();
  });

  Future<void> open(List<QueueClient<JsonModel>> queues) async {
    await QueueCapability.openWith(broker, queues: queues);
    await Postgres.migrate();
  }

  Future<void> drainUntil(bool Function() done) async {
    for (var round = 0; round < 50 && !done(); round++) {
      await QueueCapability.drain();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('runs a pushed job and acknowledges it', () async {
    final seen = <QueueMessage<Note>>[];
    final queue = textQueue(
      'welcome-emails',
      (message) async => seen.add(message),
    );
    await open([queue]);
    await queue.push(const Note('hello'));
    expect(await QueueCapability.drain(), 1);
    expect(seen.single.data.text, 'hello');
    expect(seen.single.attempt, 1);
    expect(broker.bodies('welcome-emails'), isEmpty);
  });

  test(
    'tries a failed job again at the next attempt, keeping its identifier',
    () async {
      final attempts = <(JobId<Note>, int)>[];
      final queue = textQueue('flaky-jobs', (message) async {
        attempts.add((message.id, message.attempt));
        if (message.attempt < 3) throw StateError('not yet');
      });
      await open([queue]);
      await queue.push(const Note('job'));
      await drainUntil(() => attempts.length == 3);
      expect([for (final (_, attempt) in attempts) attempt], [1, 2, 3]);
      expect({for (final (id, _) in attempts) id}, hasLength(1));
      expect(broker.bodies('flaky-jobs'), isEmpty);
      expect(broker.bodies('flaky-jobs-dead'), isEmpty);
    },
  );

  test('moves a job out of attempts to the dead-letter queue', () async {
    var runs = 0;
    final queue = textQueue('doomed-jobs', (message) async {
      runs++;
      throw StateError('always');
    }, maxRetries: 1);
    await open([queue]);
    await queue.push(const Note('job'));
    await drainUntil(() => broker.bodies('doomed-jobs-dead').isNotEmpty);
    expect(runs, 2);
    expect(
      Envelope.decode(broker.bodies('doomed-jobs-dead').single).data,
      {'text': 'job'},
    );
    expect(broker.bodies('doomed-jobs'), isEmpty);
  });

  test(
    'moves a message it cannot read to the dead-letter queue at once',
    () async {
      var runs = 0;
      final queue = textQueue('strict-jobs', (message) async => runs++);
      await open([queue]);
      await broker.publish('strict-jobs', 'not an envelope');
      await QueueCapability.drain();
      expect(runs, 0);
      expect(broker.bodies('strict-jobs-dead'), ['not an envelope']);
    },
  );

  test('counts a handler that runs past its timeout as a failure', () async {
    final attempts = <int>[];
    final queue = textQueue('slow-jobs', (message) async {
      attempts.add(message.attempt);
      if (message.attempt == 1) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }, processingTimeout: const Duration(milliseconds: 100));
    await open([queue]);
    await queue.push(const Note('job'));
    await drainUntil(() => attempts.length == 2);
    expect(attempts, [1, 2]);
  });

  test('keeps the slot of a handler past its timeout until it ends', () async {
    final release = Completer<void>();
    final started = <String>[];
    final queue = textQueue(
      'overrun-jobs',
      (message) async {
        started.add(message.data.text);
        if (message.data.text == 'slow') await release.future;
      },
      maxRetries: 0,
      processingTimeout: const Duration(milliseconds: 50),
    )..concurrency(1);
    await open([queue]);
    await queue.push(const Note('slow'));
    await queue.push(const Note('next'));
    await QueueCapability.drain();
    expect(
      started,
      ['slow'],
      reason: 'a second handler ran beside one past its timeout',
    );
    release.complete();
    await Future<void>.delayed(Duration.zero);
    await QueueCapability.drain();
    expect(started, ['slow', 'next']);
  });

  test(
    'counts a delivery the broker made again after an instance died',
    () async {
      final attempts = <int>[];
      final queue = textQueue(
        'orphan-jobs',
        (message) async => attempts.add(message.attempt),
      );
      await open([queue]);
      await queue.push(const Note('job'));
      await broker.receive(
        'orphan-jobs',
        max: 1,
        visibility: Duration.zero,
        wait: Duration.zero,
      );
      await QueueCapability.drain();
      expect(attempts, [2]);
    },
  );

  test(
    'tries a job sealed under a key it does not hold again a minute later',
    () async {
      Models.register<_Secret>(_Secret.fromJson);
      var runs = 0;
      final queue = QueueClientBuilder<_Secret>('secrets')
        ..handle((message) async => runs++);
      await open([queue]);
      await queue.push(const _Secret('code 1234'));
      await QueueCapability.drain();
      expect(runs, 0);
      expect(broker.bodies('secrets-dead'), isEmpty);
      final parked =
          (await Valkey.client.command([
                'ZRANGE',
                _keys.delayed,
                0,
                -1,
                'WITHSCORES',
              ]))!
              as List<Object?>;
      expect(parked, hasLength(2), reason: 'the job was not parked');
      final member = jsonDecode('${parked[0]}') as Map<String, Object?>;
      expect(Envelope.decode(member['body']! as String).attempt, 2);
      final wait = DateTime.fromMillisecondsSinceEpoch(
        int.parse('${parked[1]}'),
      ).difference(DateTime.now());
      expect(wait, greaterThan(const Duration(seconds: 55)));
    },
  );

  test('holds a delayed job until it is due', () async {
    final seen = <String>[];
    final queue = textQueue(
      'reminders',
      (message) async => seen.add(message.data.text),
    );
    await open([queue]);
    await queue.push(
      const Note('later'),
      delay: const Duration(milliseconds: 400),
    );
    await QueueCapability.drain();
    expect(seen, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await QueueCapability.drain();
    expect(seen, ['later']);
  });

  test(
    'runs a batch together, and tries every job of a failed batch again',
    () async {
      final batches = <List<int>>[];
      final queue = QueueClientBuilder<Note>('invoice-batches')
        ..handleBatch((messages) async {
          batches.add([for (final message in messages) message.attempt]);
          if (batches.length == 1) throw StateError('first batch fails');
        })
        ..batchSize(3)
        ..backoff(
          const Duration(milliseconds: 1),
          max: const Duration(milliseconds: 2),
        );
      await open([queue]);
      for (final text in ['a', 'b', 'c']) {
        await queue.push(Note(text));
      }
      await drainUntil(
        () => batches.length >= 2 && batches.expand((b) => b).length >= 6,
      );
      expect(batches.first, [1, 1, 1]);
      expect(batches.skip(1).expand((batch) => batch), everyElement(2));
      expect(broker.bodies('invoice-batches'), isEmpty);
    },
  );

  test(
    'moves a discarded job to the dead-letter queue without a retry',
    () async {
      var runs = 0;
      final queue = textQueue('declined-charges', (message) async {
        runs++;
        throw const JobDiscarded('card declined');
      });
      await open([queue]);
      await queue.push(const Note('charge'));
      await drainUntil(() => broker.bodies('declined-charges-dead').isNotEmpty);
      await QueueCapability.drain();
      expect(runs, 1);
      expect(broker.bodies('declined-charges-dead'), hasLength(1));
      expect(
        await Valkey.client.command(['ZCARD', _keys.delayed]),
        0,
        reason: 'a discarded job is not parked for a retry',
      );
    },
  );

  test(
    'retries a failed job after the doubled wait when its retry wait throws',
    () async {
      final log = LogRecorder();
      Logger.configure(sink: log.call);
      addTearDown(Logger.reset);
      final attempts = <int>[];
      final queue = QueueClientBuilder<Note>('throwing-waits')
        ..handle((message) async {
          attempts.add(message.attempt);
          if (message.attempt < 2) throw StateError('not yet');
        })
        ..backoff(
          const Duration(milliseconds: 1),
          max: const Duration(milliseconds: 2),
        )
        ..retryWhen((error, attempt) => throw StateError('wait broken'));
      await open([queue]);
      await queue.push(const Note('again'));
      await drainUntil(() => attempts.length >= 2);
      expect(attempts, [1, 2]);
      expect(broker.bodies('throwing-waits'), isEmpty);
      expect(
        log.entries.map((entry) => entry['message']),
        contains('retry wait failed, the doubled wait is kept'),
      );
    },
  );

  test(
    'logs a fault in the settling of a job and leaves it to the broker',
    () async {
      final log = LogRecorder();
      Logger.configure(sink: log.call);
      addTearDown(Logger.reset);
      final queue = QueueClientBuilder<Note>('faulty-settles')
        ..handle((message) async => throw const _Unprintable())
        ..retries(0);
      await open([queue]);
      await queue.push(const Note('stuck'));
      expect(await QueueCapability.drain(), 1);
      expect(broker.bodies('faulty-settles'), hasLength(1));
      expect(
        log.entries.map((entry) => entry['message']),
        contains('queue work failed, its messages are left to the broker'),
      );
    },
  );

  test('runs a snoozed job again at the same attempt', () async {
    final attempts = <int>[];
    final queue = textQueue('throttled-calls', (message) async {
      attempts.add(message.attempt);
      if (attempts.length < 3) {
        throw JobSnoozed(const Duration(milliseconds: 1));
      }
    }, maxRetries: 0);
    await open([queue]);
    await queue.push(const Note('call'));
    await drainUntil(() => attempts.length == 3);
    expect(attempts, [1, 1, 1]);
    expect(broker.bodies('throttled-calls-dead'), isEmpty);
  });

  test('refuses a snooze that is not positive', () {
    expect(() => JobSnoozed(Duration.zero), throwsArgumentError);
  });

  test(
    'waits what retryWhen chose for the error that failed the job',
    () async {
      var runs = 0;
      final queue = QueueClientBuilder<Note>('patient-jobs')
        ..handle((message) async {
          runs++;
          throw TimeoutException('provider slow');
        })
        ..retryWhen(
          (error, attempt) =>
              error is TimeoutException ? const Duration(hours: 1) : null,
        );
      await open([queue]);
      await queue.push(const Note('job'));
      await QueueCapability.drain();
      await QueueCapability.drain();
      expect(runs, 1);
      final parked = await Valkey.client.command([
        'ZRANGE',
        _keys.delayed,
        '0',
        '-1',
        'WITHSCORES',
      ]);
      final due = int.parse('${(parked! as List<Object?>)[1]}');
      expect(
        due - DateTime.now().millisecondsSinceEpoch,
        greaterThan(const Duration(minutes: 59).inMilliseconds),
      );
    },
  );

  test(
    'runs a job again, with its identifier, when its acknowledgement is lost',
    () async {
      const lease = Duration(milliseconds: 300);
      final runs = <(JobId<Note>, int)>[];
      final losing = _AckLosingBroker(broker);
      final queue = textQueue(
        'unacknowledged-jobs',
        (message) async => runs.add((message.id, message.attempt)),
      );
      await QueueCapability.openWith(losing, queues: [queue]);
      await Postgres.migrate();
      final worker = Worker<Note>(
        queue,
        losing,
        ValkeyDelayedJobs(Valkey.client, losing, _keys),
        lease: lease,
      );
      await queue.push(const Note('invoice'));
      expect(await worker.turn(wait: Duration.zero), 1);
      await worker.settled();
      expect(broker.bodies('unacknowledged-jobs'), hasLength(1));
      await Future<void>.delayed(lease * 2);
      expect(await worker.turn(wait: Duration.zero), 1);
      await worker.settled();
      expect(runs, hasLength(2), reason: 'the job ran once, then was lost');
      expect(runs.last.$1, runs.first.$1);
      expect(runs.last.$2, 2);
      expect(broker.bodies('unacknowledged-jobs'), isEmpty);
    },
  );

  test(
    'leaves a job still running at the end of the stop to come back',
    () async {
      const lease = Duration(milliseconds: 1500);
      final impatient = _ImpatientBroker(broker);
      final release = Completer<void>();
      final runs = <int>[];
      final queue = textQueue('stopped-jobs', (message) async {
        runs.add(message.attempt);
        if (runs.length == 1) await release.future;
      }, processingTimeout: const Duration(minutes: 1));
      await QueueCapability.openWith(impatient, queues: [queue]);
      await Postgres.migrate();
      final worker = Worker<Note>(
        queue,
        impatient,
        ValkeyDelayedJobs(Valkey.client, impatient, _keys),
        lease: lease,
      )..start();
      await queue.push(const Note('export'));
      while (runs.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final stopping = Stopwatch()..start();
      await worker.stop(grace: const Duration(milliseconds: 200));
      expect(stopping.elapsed, lessThan(const Duration(seconds: 2)));
      expect(broker.bodies('stopped-jobs'), hasLength(1));
      await Future<void>.delayed(lease * 2);
      final next = Worker<Note>(
        queue,
        impatient,
        ValkeyDelayedJobs(Valkey.client, impatient, _keys),
        lease: lease,
      );
      expect(await next.turn(wait: Duration.zero), 1);
      await next.settled();
      release.complete();
      expect(runs, [1, 2]);
    },
  );

  test('keeps a job hidden from other instances while it runs', () async {
    const lease = Duration(milliseconds: 300);
    final release = Completer<void>();
    final queue = textQueue('long-jobs', (message) => release.future);
    await open([queue]);
    final worker = Worker<Note>(
      queue,
      broker,
      ValkeyDelayedJobs(Valkey.client, broker, _keys),
      lease: lease,
    );
    await queue.push(const Note('report'));
    expect(await worker.turn(wait: Duration.zero), 1);
    await Future<void>.delayed(lease * 3);
    final stolen = await broker.receive(
      'long-jobs',
      max: 10,
      visibility: lease,
      wait: Duration.zero,
    );
    release.complete();
    await worker.settled();
    expect(stolen, isEmpty, reason: 'the running job was handed out again');
    expect(broker.bodies('long-jobs'), isEmpty);
  });

  test('parks the jobs over the rate limit, at the same attempt', () async {
    RateLimiter.open();
    await Valkey.client.command(['DEL', 'rl:queue:limited-sms:all']);
    final attempts = <int>[];
    final queue = QueueClientBuilder<Note>('limited-sms')
      ..handle((message) async {
        attempts.add(message.attempt);
      })
      ..rateLimit(2, per: const Duration(seconds: 30));
    await open([queue]);
    for (var index = 0; index < 5; index++) {
      await queue.push(Note('sms $index'));
    }
    await QueueCapability.drain();
    expect(attempts, [1, 1]);
    final parked =
        await Valkey.client.command(['ZRANGE', _keys.delayed, '0', '-1'])
            as List<Object?>?;
    expect(parked, hasLength(3));
    for (final member in parked!) {
      final body = (jsonDecode('$member') as Map<String, Object?>)['body'];
      expect(Envelope.decode('$body').attempt, 1);
    }
    await Valkey.client.command(['DEL', 'rl:queue:limited-sms:all']);
  });

  test(
    'receives nothing more while the limit of the whole queue holds a job',
    () async {
      RateLimiter.open();
      await Valkey.client.command(['DEL', 'rl:queue:backlog-sms:all']);
      addTearDown(
        () => Valkey.client.command(['DEL', 'rl:queue:backlog-sms:all']),
      );
      final queue = QueueClientBuilder<Note>('backlog-sms')
        ..handle((message) async {})
        ..concurrency(1)
        ..rateLimit(1, per: const Duration(minutes: 1));
      await open([queue]);
      for (var index = 0; index < 30; index++) {
        await queue.push(Note('sms $index'));
      }
      QueueCapability.start();
      await Future<void>.delayed(const Duration(seconds: 1));
      final parked =
          await Valkey.client.command(['ZCARD', _keys.delayed]) as int? ?? 0;
      expect(
        parked,
        lessThanOrEqualTo(1),
        reason: 'the backlog was parked job after job behind the limit',
      );
      expect(broker.bodies('backlog-sms'), hasLength(greaterThan(25)));
    },
  );

  test(
    'parks a job at the same attempt when the rate limit cannot be read',
    () async {
      addTearDown(() => RateLimiter.port = null);
      RateLimiter.port = (limit, key) async =>
          throw const FormatException('rate limiter down');
      var runs = 0;
      final queue = QueueClientBuilder<Note>('blind-sms')
        ..handle((message) async => runs++)
        ..retries(0)
        ..rateLimit(2, per: const Duration(seconds: 30));
      await open([queue]);
      await queue.push(const Note('sms'));
      await QueueCapability.drain();
      expect(runs, 0);
      expect(
        broker.bodies('blind-sms-dead'),
        isEmpty,
        reason: 'a rate limiter outage burned the last attempt',
      );
      final parked =
          await Valkey.client.command(['ZRANGE', _keys.delayed, '0', '-1'])
              as List<Object?>?;
      final body = (jsonDecode('${parked!.single}') as Map)['body'];
      expect(Envelope.decode('$body').attempt, 1);
    },
  );

  test('counts the rate limit per bucket when the queue names one', () async {
    RateLimiter.open();
    for (final bucket in ['a', 'b']) {
      await Valkey.client.command(['DEL', 'rl:queue:bucket-sms:$bucket']);
    }
    final seen = <String>[];
    final queue = QueueClientBuilder<Note>('bucket-sms')
      ..handle((message) async {
        seen.add(message.data.text);
      })
      ..rateLimit(1, per: const Duration(seconds: 30), by: (job) => job.text);
    await open([queue]);
    for (final text in ['a', 'a', 'b']) {
      await queue.push(Note(text));
    }
    await QueueCapability.drain();
    expect(seen, unorderedEquals(['a', 'b']));
    for (final bucket in ['a', 'b']) {
      await Valkey.client.command(['DEL', 'rl:queue:bucket-sms:$bucket']);
    }
  });

  test('refuses a setting written once the queue is open', () async {
    final queue = QueueClientBuilder<Note>('opened-jobs')
      ..handle((message) async {});
    await open([queue]);
    expect(() => queue.retries(2), throwsStateError);
  });

  test('keeps the number of handlers running under the concurrency', () async {
    var running = 0;
    var peak = 0;
    final release = Completer<void>();
    final queue = QueueClientBuilder<Note>('bounded-jobs')
      ..handle((message) async {
        running++;
        peak = running > peak ? running : peak;
        await release.future;
        running--;
      })
      ..concurrency(2);
    await open([queue]);
    for (var index = 0; index < 5; index++) {
      await queue.push(Note('job $index'));
    }
    QueueCapability.start();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(peak, 2);
    release.complete();
  });

  test('receives nothing in a turn without a free slot', () async {
    final release = Completer<void>();
    var runs = 0;
    final queue = QueueClientBuilder<Note>('full-jobs')
      ..handle((message) async {
        runs++;
        await release.future;
      })
      ..concurrency(1);
    await open([queue]);
    final worker = Worker<Note>(
      queue,
      broker,
      ValkeyDelayedJobs(Valkey.client, broker, _keys),
    );
    await queue.push(const Note('first'));
    await queue.push(const Note('second'));
    expect(await worker.turn(wait: Duration.zero), 1);
    expect(
      await worker.turn(wait: Duration.zero),
      0,
      reason: 'a turn with every slot taken received a message',
    );
    expect(runs, 1);
    release.complete();
    await worker.settled();
  });

  test('refuses two queues under one name', () {
    expect(
      () => open([
        textQueue('twin-jobs', (_) async {}),
        textQueue('twin-jobs', (_) async {}),
      ]),
      throwsA(isA<DuplicateDeclarationError>()),
    );
  });

  test('refuses a queue whose model is not registered', () {
    expect(
      () => open([
        QueueClientBuilder<_Unregistered>('unknown-jobs')..handle((_) async {}),
      ]),
      throwsA(isA<UnregisteredModelError>()),
    );
  });
}

final class _Unregistered extends JsonModel {
  const _Unregistered();

  @override
  Map<String, Object?> toJson() => const {};
}
