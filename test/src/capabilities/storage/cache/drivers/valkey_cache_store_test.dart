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
import 'package:fiber_scribe_backend/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../../support/clients.dart';
import '../../../primitives/queue/support/environment.dart';

void main() {
  late ValkeyClient client;

  setUp(() {
    client = ValkeyClient(ValkeyUrl.parse(valkeyTestUrl()));
  });

  tearDown(() => client.close());

  group('ValkeyCacheStore', () {
    cacheStoreConformity(
      () => ValkeyCacheStore(client),
      elapse: Future<void>.delayed,
    );
  });

  group('ValkeyCacheStore with a prefix', () {
    cacheStoreConformity(
      () => ValkeyCacheStore(client, prefix: 'project-a-'),
      elapse: Future<void>.delayed,
    );

    test('shares no key with a store of another prefix', () async {
      final key = 'shared-${Identifier.next()}';
      final first = ValkeyCacheStore(client, prefix: 'project-a-');
      final second = ValkeyCacheStore(client, prefix: 'project-b-');
      const hold = Duration(minutes: 1);
      await first.set(key, 'a', hold);
      await second.set(key, 'b', hold);

      expect(await first.get(key), 'a');
      expect(await second.get(key), 'b');
      expect(await first.claim('$key:lock', 'x', hold), isTrue);
      expect(await second.claim('$key:lock', 'y', hold), isTrue);
      await second.delete([key]);
      expect(await first.get(key), 'a');
      expect(await client.command(['GET', 'project-a-$key']), 'a');
      await first.delete([key, '$key:lock']);
      await second.delete(['$key:lock']);
    });

    test('refuses a prefix that is too long or holds another character', () {
      for (final prefix in ['a' * 17, 'Upper', 'with space', 'a:b', '{a}']) {
        expect(
          () => ValkeyCacheStore(client, prefix: prefix),
          throwsArgumentError,
          reason: prefix,
        );
      }
    });
  });

  group('DistributedLock.releaseAfter on Valkey', () {
    late String key;
    late CacheStore? previous;

    setUp(() {
      key = 'release-after-${Identifier.next()}';
      previous = CacheStore.use(ValkeyCacheStore(client));
    });

    tearDown(() async {
      await client.command(['DEL', key, 'lock:$key']);
      CacheStore.use(previous);
    });

    test('writes the value and frees the lock of its holder', () async {
      final lock = DistributedLock(
        'lock:$key',
        hold: const Duration(seconds: 5),
      );
      expect(await lock.claim(), isTrue);

      final released = await lock.releaseAfter((
        key,
        'value',
        const Duration(minutes: 1),
      ));

      expect(released, isTrue);
      expect(await client.command(['GET', key]), 'value');
      expect(await client.command(['TTL', key]), inInclusiveRange(59, 60));
      expect(await client.command(['EXISTS', 'lock:$key']), 0);
    });

    test('writes nothing and keeps a lock another holder took', () async {
      final first = DistributedLock(
        'lock:$key',
        hold: const Duration(seconds: 5),
      );
      final second = DistributedLock(
        'lock:$key',
        hold: const Duration(seconds: 5),
      );
      expect(await second.claim(), isTrue);

      final released = await first.releaseAfter((
        key,
        'value',
        const Duration(minutes: 1),
      ));

      expect(released, isFalse);
      expect(await client.command(['GET', key]), isNull);
      expect(await client.command(['EXISTS', 'lock:$key']), 1);
    });
  });
}
