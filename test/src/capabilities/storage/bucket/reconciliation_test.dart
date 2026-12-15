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

import 'dart:convert';
import 'dart:typed_data';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/storage/bucket/object_store.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import 'support/environment.dart';

final Uint8List _pdf = Uint8List.fromList(ascii.encode('%PDF-1.7 body'));

BucketClientBuilder _contracts() => BucketClientBuilder('contracts')
  ..private('contracts/{id}')
  ..accept(const [FileType.pdf], maxSize: const Size.kilobytes(1));

Future<void> _putStray(String key, Visibility visibility) => BucketCapability.store.put(
  key,
  _pdf,
  visibility: visibility,
  contentType: 'application/pdf',
  inline: true,
);

Future<List<String>> _keysIn(Visibility visibility) async {
  final store = BucketCapability.store as CheckedObjectStore;
  final listing = await store.listAfter(visibility, '', 1000);
  return [for (final object in listing.objects) object.key];
}

void _reconciliation(
  String name, {
  required String Function() address,
  required Future<void> Function(String address) create,
  required Future<void> Function(String address) drop,
  required bool signsWithTheClock,
}) {
  group(name, () {
    late String url;

    setUpAll(() async {
      url = address();
      await create(url);
    });
    tearDownAll(() => drop(url));

    setUp(() async {
      await TestDatabase.open();
      await BucketCapability.open(url);
      await Postgres.migrate();
    });
    tearDown(() async {
      for (final visibility in Visibility.values) {
        await BucketCapability.store.remove(
          await _keysIn(visibility),
          visibility,
        );
      }
      await BucketCapability.reset();
      await TestDatabase.close();
      Migrations.reset();
    });

    test('reports an object no row knows once older than the grace, and '
        'keeps every object in its bucket', () async {
      await _contracts().upload(_pdf, ['kept'], filename: 'c.pdf');
      await _putStray('contracts/stray', Visibility.private);
      await _putStray('contracts/kept', Visibility.public);

      final young = await BucketCapability.reconcile(Visibility.private);
      expect(young.orphans, isEmpty);

      final private = await BucketCapability.reconcile(
        Visibility.private,
        grace: Duration.zero,
      );
      final public = await BucketCapability.reconcile(
        Visibility.public,
        grace: Duration.zero,
      );

      expect(private.orphans, ['contracts/stray']);
      expect(private.next, isNull);
      expect(public.orphans, ['contracts/kept']);
      expect(await _keysIn(Visibility.private), [
        'contracts/kept',
        'contracts/stray',
      ]);
      expect(await _keysIn(Visibility.public), ['contracts/kept']);
      expect(await _contracts().read(['kept']), _pdf);
    });

    test('removes the orphans it is given, except a key indexed in this '
        'bucket since', () async {
      await _contracts().upload(_pdf, ['kept'], filename: 'c.pdf');
      await _putStray('contracts/stray', Visibility.private);
      await _putStray('contracts/late', Visibility.private);
      await _putStray('contracts/kept', Visibility.public);
      final private = await BucketCapability.reconcile(
        Visibility.private,
        grace: Duration.zero,
      );
      await _contracts().upload(_pdf, ['late'], filename: 'c.pdf');

      final removed = await BucketCapability.removeOrphans(
        Visibility.private,
        private.orphans,
      );
      final removedPublic = await BucketCapability.removeOrphans(
        Visibility.public,
        ['contracts/kept'],
      );

      expect(private.orphans, ['contracts/late', 'contracts/stray']);
      expect(removed, ['contracts/stray']);
      expect(removedPublic, ['contracts/kept']);
      expect(await _keysIn(Visibility.private), [
        'contracts/kept',
        'contracts/late',
      ]);
      expect(await _keysIn(Visibility.public), isEmpty);
    });

    test('keeps the file an upload in parts left, even when it is given '
        'as an orphan', () async {
      await _contracts().upload(_pdf, ['kept'], filename: 'c.pdf');
      await _putStray('.uploads/0123abcd', Visibility.private);

      final removed = await BucketCapability.removeOrphans(
        Visibility.private,
        ['.uploads/0123abcd'],
      );

      final kept = await BucketCapability.store.get(
        '.uploads/0123abcd',
        Visibility.private,
      );
      await BucketCapability.store.remove([
        '.uploads/0123abcd',
      ], Visibility.private);

      expect(removed, isEmpty);
      expect(kept, isNotNull, reason: 'the file of the upload stays');
    });

    test('removes no orphan while the whole index is empty', () async {
      await _putStray('contracts/stray', Visibility.private);

      final removed = await BucketCapability.removeOrphans(
        Visibility.private,
        ['contracts/stray'],
      );

      expect(removed, isEmpty);
      expect(await _keysIn(Visibility.private), ['contracts/stray']);
    });

    test('reports a row whose object is gone, and keeps the row', () async {
      await _contracts().upload(_pdf, ['lost'], filename: 'c.pdf');
      await _contracts().upload(_pdf, ['here'], filename: 'c.pdf');
      await BucketCapability.store.remove([
        'contracts/lost',
      ], Visibility.private);

      final step = await BucketCapability.reconcile(
        Visibility.private,
        grace: Duration.zero,
      );

      expect(step.missing, ['contracts/lost']);
      expect(step.orphans, isEmpty);
      expect(await _contracts().find(['lost']), isNotNull);
    });

    test('walks a bucket in bounded steps that chain to its end', () async {
      await _contracts().upload(_pdf, ['a'], filename: 'c.pdf');
      for (final id in ['b', 'c', 'd', 'e']) {
        await _putStray('contracts/$id', Visibility.private);
      }

      final orphans = <String>[];
      final stops = <String?>[];
      var after = '';
      do {
        final step = await BucketCapability.reconcile(
          Visibility.private,
          after: after,
          limit: 2,
          grace: Duration.zero,
        );
        orphans.addAll(step.orphans);
        stops.add(step.next);
        after = step.next ?? '';
      } while (after.isNotEmpty);

      expect(orphans, [
        'contracts/b',
        'contracts/c',
        'contracts/d',
        'contracts/e',
      ]);
      expect(stops, ['contracts/b', 'contracts/d', null]);
      expect(await _keysIn(Visibility.private), hasLength(5));
    });

    if (!signsWithTheClock) {
      test(
        'reconciles both buckets from where its last run stopped, as its '
        'cron',
        () async {
          await _contracts().upload(_pdf, ['kept'], filename: 'c.pdf');
          await _putStray('contracts/a', Visibility.private);
          await _putStray('contracts/z', Visibility.private);
          await _putStray('contracts/p', Visibility.public);
          final clock = FixedClock(
            DateTime.now().toUtc().add(const Duration(hours: 2)),
          );
          Clock.use(clock.now);
          final cache = MemoryCacheStore();
          CacheStore.use(cache);
          CronCapability.open(crons: [BucketCapability.reconciliation]);
          addTearDown(() async {
            await CronCapability.close();
            CronCapability.reset();
            CacheStore.use(null);
            Clock.reset();
          });
          await cache.set(
            'bucket:reconcile:private',
            'contracts/m',
            const Duration(minutes: 1),
          );

          expect(
            await CronCapability.trigger(BucketCapability.reconciliation),
            isTrue,
          );

          expect(await _keysIn(Visibility.private), [
            'contracts/a',
            'contracts/kept',
            'contracts/z',
          ]);
          expect(await _keysIn(Visibility.public), ['contracts/p']);
          expect(await cache.get('bucket:reconcile:private'), '');
          expect(await cache.get('bucket:reconcile:public'), '');
        },
      );
    }

    test('runs twice at once without failing, and reports the same '
        'orphans', () async {
      await _contracts().upload(_pdf, ['kept'], filename: 'c.pdf');
      for (var index = 0; index < 6; index++) {
        await _putStray('contracts/stray$index', Visibility.private);
      }

      final steps = await Future.wait([
        for (var run = 0; run < 2; run++)
          BucketCapability.reconcile(
            Visibility.private,
            grace: Duration.zero,
          ),
      ]);

      expect(steps.first.orphans, hasLength(6));
      expect(steps.last.orphans, steps.first.orphans);
      expect(await _keysIn(Visibility.private), hasLength(7));
    });
  });
}

void main() {
  _reconciliation(
    'On SeaweedFS',
    address: () => Uri.parse(
      s3TestUrl(),
    ).replace(host: 'recon-${Identifier.next()}').toString(),
    create: createS3Buckets,
    drop: dropS3Buckets,
    signsWithTheClock: true,
  );
  _reconciliation(
    'On the Cloud Storage emulator',
    address: () => Uri.parse(
      gcsTestUrl(),
    ).replace(host: 'recon-${Identifier.next()}').toString(),
    create: createGcsBuckets,
    drop: dropGcsBuckets,
    signsWithTheClock: false,
  );

  test('refuses a store that cannot list its buckets', () async {
    await BucketCapability.openWith(MemoryObjectStore());
    addTearDown(() async {
      await BucketCapability.reset();
      Migrations.reset();
    });

    expect(
      () => BucketCapability.reconcile(Visibility.private),
      throwsStateError,
    );
  });
}
