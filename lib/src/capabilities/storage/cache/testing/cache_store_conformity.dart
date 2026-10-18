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

import 'package:scribe/src/capabilities/storage/cache/cache_store.dart';
import 'package:scribe/src/types/values/identifier.dart';
import 'package:test/test.dart';

/// Checks that a [CacheStore] keeps the promises the cache is written
/// against, so that the in-memory store and Valkey are interchangeable.
///
/// The cache and the shared lock are written against the port alone, so a
/// store that rounds a lifetime down, or lets someone else release a lock,
/// breaks them only where that store runs. Running the same tests on every
/// store keeps the test doubles honest too.
///
/// The tests cover reads alone and in a batch, lifetimes, deletion, claims
/// that only their holder releases or extends, and a write that only the
/// holder of a lock makes.
/// [create] gives a fresh, empty store. [elapse] lets a lifetime pass:
/// moving a fake clock for the in-memory store, waiting for Valkey, whose
/// lifetimes run on its own clock.
///
/// The test file of each store calls it inside a group.
///
/// ```dart
/// group('MemoryCacheStore', () {
///   cacheStoreConformity(
///     MemoryCacheStore.new,
///     elapse: (duration) async => clock.advance(duration),
///   );
/// });
/// ```
void cacheStoreConformity(
  CacheStore Function() create, {
  required Future<void> Function(Duration duration) elapse,
}) {
  late CacheStore store;
  final prefix = 'conformity-${Identifier.next()}';
  String key(String name) => '$prefix/$name';

  setUp(() => store = create());

  test('a value written comes back, alone and in a batch, in order', () async {
    await store.set(key('a'), 'one', const Duration(minutes: 1));
    await store.setMany([
      (key('b'), 'two', const Duration(minutes: 1)),
      (key('c'), 'three', const Duration(minutes: 1)),
    ]);
    expect(await store.get(key('a')), 'one');
    expect(await store.getMany([key('c'), key('missing'), key('b')]), [
      'three',
      null,
      'two',
    ]);
  });

  test('a key never written answers null', () async {
    expect(await store.get(key('never')), isNull);
    expect(await store.getMany(const []), isEmpty);
  });

  test('an entry past its lifetime is gone', () async {
    await store.set(key('short'), 'v', const Duration(seconds: 1));
    await elapse(const Duration(milliseconds: 1500));
    expect(await store.get(key('short')), isNull);
  });

  test('a deleted key is gone, and deleting a missing one succeeds', () async {
    await store.set(key('d'), 'v', const Duration(minutes: 1));
    await store.delete([key('d'), key('never')]);
    expect(await store.get(key('d')), isNull);
  });

  test('a claim succeeds once, and only its holder releases it', () async {
    expect(
      await store.claim(key('lock'), 'first', const Duration(minutes: 1)),
      isTrue,
    );
    expect(
      await store.claim(key('lock'), 'second', const Duration(minutes: 1)),
      isFalse,
    );
    expect(await store.release(key('lock'), 'second'), isFalse);
    expect(await store.release(key('lock'), 'first'), isTrue);
    expect(
      await store.claim(key('lock'), 'second', const Duration(minutes: 1)),
      isTrue,
    );
  });

  test('only the holder of a claim extends it, and it then lives on', () async {
    const hold = Duration(seconds: 2);
    expect(await store.claim(key('lease'), 'holder', hold), isTrue);
    expect(await store.extend(key('lease'), 'other', hold), isFalse);
    await elapse(const Duration(milliseconds: 1500));
    expect(await store.extend(key('lease'), 'holder', hold), isTrue);
    await elapse(const Duration(milliseconds: 1500));
    expect(
      await store.claim(key('lease'), 'other', hold),
      isFalse,
      reason: 'the extended claim outlives its first two seconds',
    );
    await elapse(const Duration(milliseconds: 1000));
    expect(await store.extend(key('lease'), 'holder', hold), isFalse);
    expect(await store.claim(key('lease'), 'other', hold), isTrue);
  });

  test('a holder writes and frees its lock in one step', () async {
    const hold = Duration(minutes: 1);
    expect(await store.claim(key('fill-lock'), 'holder', hold), isTrue);
    expect(
      await store.releaseAfter(
        (key('fill'), 'computed', hold),
        key('fill-lock'),
        'holder',
      ),
      isTrue,
    );
    expect(await store.get(key('fill')), 'computed');
    expect(await store.claim(key('fill-lock'), 'next', hold), isTrue);
  });

  test('a lock lost or removed writes nothing', () async {
    const hold = Duration(minutes: 1);
    expect(await store.claim(key('lost-lock'), 'other', hold), isTrue);
    expect(
      await store.releaseAfter(
        (key('lost'), 'stale', hold),
        key('lost-lock'),
        'holder',
      ),
      isFalse,
    );
    expect(
      await store.releaseAfter(
        (key('lost'), 'stale', hold),
        key('never-locked'),
        'holder',
      ),
      isFalse,
    );
    expect(await store.get(key('lost')), isNull);
    expect(await store.release(key('lost-lock'), 'other'), isTrue);
  });
}
