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
import 'dart:io';

import 'package:meta/meta.dart';
import 'package:scribe/scribe.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';

final class _BrokenStore implements CacheStore {
  Never _fail() => throw const ValkeyUnavailable('down');

  @override
  Future<String?> get(String key) async => _fail();

  @override
  Future<List<String?>> getMany(List<String> keys) async => _fail();

  @override
  Future<void> set(String key, String value, Duration ttl) async => _fail();

  @override
  Future<void> setMany(List<(String, String, Duration)> entries) async =>
      _fail();

  @override
  Future<void> delete(List<String> keys) async => _fail();

  @override
  Future<bool> claim(String key, String token, Duration hold) async => _fail();

  @override
  Future<bool> release(String key, String token) async => _fail();

  @override
  Future<bool> extend(String key, String token, Duration hold) async => _fail();

  @override
  Future<bool> releaseAfter(
    (String, String, Duration) write,
    String key,
    String token,
  ) async => _fail();
}

final class _ExtensionCounter implements CacheStore {
  _ExtensionCounter(this.inner);

  final MemoryCacheStore inner;
  int extensions = 0;

  @override
  Future<bool> extend(String key, String token, Duration hold) {
    extensions++;
    return inner.extend(key, token, hold);
  }

  @override
  Future<String?> get(String key) => inner.get(key);

  @override
  Future<List<String?>> getMany(List<String> keys) => inner.getMany(keys);

  @override
  Future<void> set(String key, String value, Duration ttl) =>
      inner.set(key, value, ttl);

  @override
  Future<void> setMany(List<(String, String, Duration)> entries) =>
      inner.setMany(entries);

  @override
  Future<void> delete(List<String> keys) => inner.delete(keys);

  @override
  Future<bool> claim(String key, String token, Duration hold) =>
      inner.claim(key, token, hold);

  @override
  Future<bool> release(String key, String token) => inner.release(key, token);

  @override
  Future<bool> releaseAfter(
    (String, String, Duration) write,
    String key,
    String token,
  ) => inner.releaseAfter(write, key, token);
}

const double _betaThatMissesOnceInAMillionRuns = 1000000000;

Future<void> _storeEnvelopeUnderK(CacheStore store, String envelope) async {
  await store.set('g:test:counter', 'generation-1', const Duration(days: 1));
  await store.set('c:{test:counter/k}', envelope, const Duration(days: 1));
}

@immutable
final class _Count extends JsonModel {
  const _Count(this.n);

  factory _Count.fromJson(Map<String, Object?> json) =>
      _Count(json['n']! as int);

  final int n;

  @override
  Map<String, Object?> toJson() => {'n': n};

  @override
  bool operator ==(Object other) => other is _Count && other.n == n;

  @override
  int get hashCode => n.hashCode;

  @override
  String toString() => '_Count($n)';
}

CacheClientBuilder<_Count> _counter({
  Duration ttl = const Duration(minutes: 1),
  double beta = 0,
}) => CacheClientBuilder<_Count>('test:counter')
  ..lifetime(ttl)
  ..earlyRefresh(beta);

void main() {
  late FixedClock clock;
  late MemoryCacheStore store;
  late LogRecorder log;

  setUp(() {
    Models.register<_Count>(_Count.fromJson);
    clock = FixedClock(DateTime.utc(2026, 10));
    Clock.use(clock.now);
    store = MemoryCacheStore();
    CacheStore.use(store);
    log = LogRecorder();
    Logger.configure(sink: log.call);
  });

  tearDown(() {
    CacheStore.use(null);
    Clock.reset();
    Logger.reset();
  });

  group('CacheStore', () {
    test('says the cache store is filled by the server, or by a test', () {
      CacheStore.use(null);
      expect(
        () => CacheStore.current,
        throwsA(
          isA<BindingError>().having(
            (e) => e.message,
            'message',
            'the cache was never opened.\n'
                'The generated server opens it before init; in a test, call '
                'CacheStore.use with a MemoryCacheStore.',
          ),
        ),
      );
    });
  });

  group('CacheCapability.open', () {
    test('refuses to open before Valkey is open', () {
      expect(CacheCapability.open, throwsStateError);
    });

    test('makes Valkey the store of every cache', () async {
      await Valkey.open(Platform.environment['VALKEY_TEST_URL'] ?? '');
      addTearDown(Valkey.close);
      CacheCapability.open();
      final id = Identifier.next();
      await _counter().set(id, const _Count(7));
      expect(
        await Valkey.client.command(['EXISTS', 'c:{test:counter/$id}']),
        1,
        reason: 'the entry lives in Valkey, not in a memory store',
      );
    });

    test('puts the prefix of the project before every key', () async {
      await Valkey.open(Platform.environment['VALKEY_TEST_URL'] ?? '');
      addTearDown(Valkey.close);
      CacheCapability.open(prefix: 'project-a-');
      final id = Identifier.next();
      await _counter().set(id, const _Count(7));
      expect(
        await Valkey.client.command([
          'EXISTS',
          'project-a-c:{test:counter/$id}',
          'project-a-g:test:counter',
        ]),
        2,
      );
      expect(
        await Valkey.client.command(['EXISTS', 'c:{test:counter/$id}']),
        0,
        reason: 'a project without the prefix does not see the entry',
      );
    });
  });

  group('CacheClient', () {
    test('a value set comes back, under the namespace and a slash', () async {
      final cache = _counter();
      await cache.set('a', const _Count(1));
      await cache.setMany({'b': const _Count(2), 'c': const _Count(3)});
      expect(await cache.get('a'), const _Count(1));
      expect(await cache.getMany(['c', 'x', 'b']), [
        const _Count(3),
        null,
        const _Count(2),
      ]);
      expect(await store.get('c:{test:counter/a}'), isNotNull);
    });

    test('an entry expires after its lifetime and its jitter', () async {
      final cache = _counter(ttl: const Duration(minutes: 10));
      await cache.set('a', const _Count(1));
      clock.advance(const Duration(minutes: 9));
      expect(await cache.get('a'), const _Count(1));
      clock.advance(const Duration(minutes: 2));
      expect(await cache.get('a'), isNull);
    });

    test('upsert computes once for ten callers at the same time', () async {
      final cache = _counter();
      var computations = 0;
      final gate = Completer<void>();
      Future<_Count> compute() async {
        computations++;
        await gate.future;
        return const _Count(42);
      }

      final callers = [for (var i = 0; i < 10; i++) cache.upsert('k', compute)];
      gate.complete();
      expect(await Future.wait(callers), List.filled(10, const _Count(42)));
      expect(computations, 1);
      expect(
        await cache.upsert('k', () async => const _Count(0)),
        const _Count(42),
      );
    });

    test(
      'upsert waits for the instance that holds the lock, even past 500 ms',
      () async {
        final cache = _counter();
        expect(
          await store.claim(
            'l:{test:counter/k}',
            'other',
            CacheCapability.lockHold,
          ),
          isTrue,
        );
        var computations = 0;
        Timer(
          const Duration(milliseconds: 900),
          () => cache.set('k', const _Count(7)),
        );
        final value = await cache.upsert('k', () async {
          computations++;
          return const _Count(1);
        });
        expect(
          value,
          const _Count(7),
          reason: 'the value of the holder is read',
        );
        expect(computations, 0, reason: 'only the holder computes');
      },
    );

    test(
      'upsert computes once the lock is free and nothing was written',
      () async {
        final cache = _counter();
        expect(
          await store.claim(
            'l:{test:counter/j}',
            'other',
            CacheCapability.lockHold,
          ),
          isTrue,
        );
        Timer(
          const Duration(milliseconds: 300),
          () => store.release('l:{test:counter/j}', 'other'),
        );
        final stopwatch = Stopwatch()..start();
        expect(
          await cache.upsert('j', () async => const _Count(3)),
          const _Count(3),
        );
        expect(
          stopwatch.elapsed,
          lessThan(const Duration(seconds: 2)),
          reason: 'a freed lock is claimed without waiting for its hold',
        );
      },
    );

    test('a fill that read the source before a delete does not write '
        'its value after it', () async {
      final cache = _counter();
      final reading = Completer<void>();
      final answer = Completer<void>();
      final fill = cache.upsert('k', () async {
        reading.complete();
        await answer.future;
        return const _Count(1);
      });
      await reading.future;
      await cache.delete('k');
      answer.complete();

      expect(await fill, const _Count(1), reason: 'its caller gets its value');
      expect(
        await cache.get('k'),
        isNull,
        reason: 'the value read before the delete would be stale',
      );
    });

    test('a fill that read the source before a set does not overwrite '
        'the value set', () async {
      final cache = _counter();
      final reading = Completer<void>();
      final answer = Completer<void>();
      final fill = cache.upsert('k', () async {
        reading.complete();
        await answer.future;
        return const _Count(1);
      });
      await reading.future;
      await cache.set('k', const _Count(2));
      answer.complete();
      await fill;

      expect(await cache.get('k'), const _Count(2));
    });

    test('an early refresh that read the source before a delete does not '
        'write its value after it', () async {
      final cache = _counter(
        ttl: const Duration(seconds: 10),
        beta: _betaThatMissesOnceInAMillionRuns,
      );
      await cache.upsert('k', () async {
        clock.advance(const Duration(milliseconds: 10));
        return const _Count(1);
      });
      clock.advance(const Duration(seconds: 9));
      final reading = Completer<void>();
      final answer = Completer<void>();
      final done = Completer<void>();
      await cache.upsert('k', () async {
        reading.complete();
        await answer.future;
        scheduleMicrotask(done.complete);
        return const _Count(2);
      });
      await reading.future;
      await cache.delete('k');
      answer.complete();
      await done.future;
      await Future<void>.delayed(Duration.zero);

      expect(await cache.get('k'), isNull);
    });

    test('a computation that outlives the hold of its lock still writes '
        'its value', () async {
      final cache = _counter();
      final value = await cache.upsert('k', () async {
        clock.advance(CacheCapability.lockHold * 0.8);
        await Future<void>.delayed(CacheCapability.lockHold * 0.6);
        clock.advance(CacheCapability.lockHold * 0.8);
        return const _Count(5);
      });

      expect(value, const _Count(5));
      expect(
        await cache.get('k'),
        const _Count(5),
        reason: 'the holder extended its lock while it computed',
      );
    });

    test(
      'a computation that hangs stops extending its lock after a minute',
      () async {
        final counter = _ExtensionCounter(store);
        CacheStore.use(counter);
        final cache = _counter();
        final hung = Completer<_Count>();
        final answered = cache.upsert('k', () => hung.future);
        await Future<void>.delayed(CacheCapability.lockHold * 0.6);
        expect(
          counter.extensions,
          1,
          reason: 'the holder did not extend at all',
        );
        clock.advance(const Duration(minutes: 1, seconds: 1));
        await Future<void>.delayed(CacheCapability.lockHold * 0.6);
        expect(
          counter.extensions,
          1,
          reason: 'a computation that hangs held its lock for ever',
        );
        hung.complete(const _Count(1));
        await answered;
      },
    );

    test('a failing compute propagates and stores nothing', () async {
      final cache = _counter();
      await expectLater(
        cache.upsert('k', () async => throw StateError('source down')),
        throwsStateError,
      );
      expect(await cache.get('k'), isNull);
    });

    test('an entry its model cannot read is a miss, logged', () async {
      final cache = _counter();
      await _storeEnvelopeUnderK(
        store,
        '{"v":{"count":5},"e":${clock.now().add(const Duration(seconds: 30)).millisecondsSinceEpoch},"c":0,"g":"generation-1"}',
      );

      expect(await cache.get('k'), isNull);
      expect(
        await cache.upsert('k', () async => const _Count(6)),
        const _Count(6),
      );
      expect(await cache.get('k'), const _Count(6));
      expect(
        log.entries.first['message'],
        'cache entry unreadable, answering as a miss',
      );
    });

    test('a broken store answers a read as a miss, logged', () async {
      CacheStore.use(_BrokenStore());
      final cache = _counter();
      expect(await cache.get('a'), isNull);
      expect(await cache.getMany(['a']), [null]);
      expect(
        await cache.upsert('a', () async => const _Count(7)),
        const _Count(7),
      );
      expect(log.entries, isNotEmpty);
      expect(log.entries.every((e) => e['severity'] == 'WARNING'), isTrue);
    });

    test('a broken store throws every write and every invalidation', () async {
      CacheStore.use(_BrokenStore());
      final cache = _counter();
      final refused = throwsA(isA<ValkeyUnavailable>());
      await expectLater(cache.set('a', const _Count(1)), refused);
      await expectLater(cache.setMany({'a': const _Count(1)}), refused);
      await expectLater(cache.delete('a'), refused);
      await expectLater(cache.deleteMany(['a', 'b']), refused);
      await expectLater(cache.clear(), refused);
    });

    test('a Valkey that refuses the connection fails an invalidation, '
        'not a read', () async {
      final client = ValkeyClient(
        ValkeyUrl.parse('valkey://127.0.0.1:1?connect_timeout_ms=500'),
      );
      addTearDown(client.close);
      CacheStore.use(ValkeyCacheStore(client));
      final cache = _counter();
      expect(await cache.get('a'), isNull);
      await expectLater(cache.delete('a'), throwsA(isA<ValkeyException>()));
    });

    test('an entry close to expiry is refreshed in the background', () async {
      final cache = _counter(
        ttl: const Duration(seconds: 10),
        beta: _betaThatMissesOnceInAMillionRuns,
      );
      expect(
        await cache.upsert('k', () async {
          clock.advance(const Duration(milliseconds: 10));
          return const _Count(1);
        }),
        const _Count(1),
      );
      clock.advance(const Duration(seconds: 9));
      final refreshed = Completer<void>();
      expect(
        await cache.upsert('k', () async {
          refreshed.complete();
          return const _Count(2);
        }),
        const _Count(1),
      );
      await refreshed.future;
      await Future<void>.delayed(Duration.zero);
      expect(await cache.get('k'), const _Count(2));
    });

    test(
      'an entry past its expiry is a miss though the store keeps it',
      () async {
        final cache = _counter();
        await _storeEnvelopeUnderK(
          store,
          '{"v":{"n":5},"e":${clock.now().subtract(const Duration(seconds: 1)).millisecondsSinceEpoch},"c":0,"g":"generation-1"}',
        );
        expect(
          await cache.get('k'),
          isNull,
          reason:
              'the envelope says it expired, so the stored value is not served',
        );
      },
    );

    test('an entry claiming more life than allowed is brought back', () async {
      final cache = _counter(ttl: const Duration(seconds: 10));
      await _storeEnvelopeUnderK(
        store,
        '{"v":{"n":5},"e":${clock.now().add(const Duration(days: 1)).millisecondsSinceEpoch},"c":0,"g":"generation-1"}',
      );
      expect(await cache.get('k'), const _Count(5));
      clock.advance(const Duration(seconds: 11));
      expect(await cache.get('k'), const _Count(5));
    });

    test('an entry of another generation, or of none, is a miss', () async {
      final cache = _counter();
      final expires = clock
          .now()
          .add(const Duration(seconds: 30))
          .millisecondsSinceEpoch;
      await _storeEnvelopeUnderK(
        store,
        '{"v":{"n":5},"e":$expires,"c":0,"g":"generation-0"}',
      );
      expect(await cache.get('k'), isNull);
      await _storeEnvelopeUnderK(store, '{"v":{"n":5},"e":$expires,"c":0}');
      expect(
        await cache.get('k'),
        isNull,
        reason: 'an entry written before generations existed is cold',
      );
    });

    test('clear empties the namespace in one write, and no other', () async {
      final cache = _counter();
      final other = CacheClientBuilder<_Count>('test:other');
      await cache.setMany({'a': const _Count(1), 'b': const _Count(2)});
      await other.set('a', const _Count(3));
      final keysBefore = store.length;

      await cache.clear();

      expect(await cache.getMany(['a', 'b']), [null, null]);
      expect(await other.get('a'), const _Count(3));
      expect(
        store.length,
        keysBefore,
        reason: 'the generation is replaced, no entry is walked or removed',
      );
      await cache.set('a', const _Count(4));
      expect(await cache.get('a'), const _Count(4));
    });

    test('a fill that read the source before a clear does not land after '
        'it', () async {
      final cache = _counter();
      final reading = Completer<void>();
      final answer = Completer<void>();
      final fill = cache.upsert('k', () async {
        reading.complete();
        await answer.future;
        return const _Count(1);
      });
      await reading.future;
      await cache.clear();
      answer.complete();

      expect(await fill, const _Count(1));
      expect(await cache.get('k'), isNull);
    });

    test('refuses a namespace that could collide or a lifetime under 1 s', () {
      for (final key in ['', 'Bad', 'a/b', 'a*', 'with space']) {
        expect(
          () => CacheClientBuilder<_Count>(key),
          throwsArgumentError,
          reason: key,
        );
      }
      expect(
        () => _counter(ttl: const Duration(milliseconds: 500)),
        throwsArgumentError,
      );
    });

    test('keeps its entries the default lifetime unless told otherwise', () {
      final cache = CacheClientBuilder<_Count>('test:default');
      expect(cache.ttl, CacheCapability.defaultTtl);
      expect(cache.beta, 1);
    });

    test('refuses a setting given twice, or once it served a call', () async {
      expect(
        () => _counter()..lifetime(const Duration(minutes: 2)),
        throwsA(isA<DuplicateDeclarationError>()),
      );
      final cache = CacheClientBuilder<_Count>('test:sealed');
      await cache.get('1');
      expect(
        () => cache.lifetime(const Duration(minutes: 2)),
        throwsStateError,
      );
    });
  });

  group('DistributedLock', () {
    test('is held by one holder until released or expired', () async {
      final first = DistributedLock('job', hold: const Duration(seconds: 5));
      final second = DistributedLock('job', hold: const Duration(seconds: 5));
      expect(await first.claim(), isTrue);
      expect(await second.claim(), isFalse);
      expect(await second.release(), isFalse);
      clock.advance(const Duration(seconds: 6));
      expect(await second.claim(), isTrue);
      expect(await first.release(), isFalse);
    });

    test('writes a value and frees the lock while held, and writes nothing '
        'once lost', () async {
      final lock = DistributedLock('lock:x', hold: const Duration(seconds: 5));
      final other = DistributedLock('lock:x', hold: const Duration(seconds: 5));
      expect(await lock.claim(), isTrue);

      expect(
        await lock.releaseAfter(('x', 'value', const Duration(minutes: 1))),
        isTrue,
      );
      expect(await store.get('x'), 'value');
      expect(await other.claim(), isTrue, reason: 'the lock was not freed');
      expect(
        await lock.releaseAfter(('x', 'later', const Duration(minutes: 1))),
        isFalse,
      );
      expect(await store.get('x'), 'value');
    });
  });
}
