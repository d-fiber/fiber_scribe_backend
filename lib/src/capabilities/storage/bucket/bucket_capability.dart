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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/primitives/cron/cron_client.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/schedule.dart';
import 'package:scribe/src/capabilities/storage/bucket/bucket_url.dart';
import 'package:scribe/src/capabilities/storage/bucket/drivers/gcs_object_store.dart';
import 'package:scribe/src/capabilities/storage/bucket/drivers/s3_object_store.dart';
import 'package:scribe/src/capabilities/storage/bucket/index/gen/database.dart';
import 'package:scribe/src/capabilities/storage/bucket/index/stored_object.dart';
import 'package:scribe/src/capabilities/storage/bucket/object_store.dart';
import 'package:scribe/src/capabilities/storage/bucket/reconciliation.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/capabilities/storage/cache/cache_store.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/migrations.dart';
import 'package:scribe/src/clients/postgres/table/table.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The journal of `storage`, which names where public objects are read
/// from.
const Logger _log = Logger('bucket');

/// The files of the server: the buckets they live in, and the index that
/// knows them.
///
/// The provider of the buckets changes with the target, SeaweedFS on a VPS,
/// S3 on AWS and Cloud Storage on Google Cloud, and the route that sends a
/// file must not see the difference. Every file is reached through a
/// declared `BucketClient`, checked on the way in and indexed in Postgres,
/// so that a copy of the buckets and a dump of the index move a project
/// with its files.
///
/// [open] reads `BUCKET_URL`, picks the driver and checks both buckets;
/// [objects] is the index. It checks no access: the route decides who may
/// touch which file.
///
/// A project writes none of the opening: when `BUCKET_URL` is set, the
/// generated server opens it, with `PUBLIC_BUCKET_URL` when given, before
/// `init` and the migrations, which then create the index, and
/// `closeOnSignal` calls [close]. Routes upload and read through the
/// declarations of the class `Bucket` of the project's `lib/gen/`.
///
/// ```dart
/// await BucketCapability.open(environment.get<String>('BUCKET_URL'));
/// final result = await Bucket.avatars.upload(bytes, [userId], filename: 'me.png');
/// ```
abstract final class BucketCapability {
  /// What this class holds between calls, in one object, so that
  /// [reset] forgets all of it at once.
  static _BucketState _state = _BucketState();

  /// The index of the stored files, one row per object, which scribe
  /// declares and migrates with the storage.
  static TableClient<
    IndexedObject,
    ObjectKey,
    IndexedObjectWhere,
    IndexedObjectUpdate,
    IndexedObjectDraft
  >
  get objects => indexedObjectTable;

  /// Claims [head], the first segment of [template], for one declaration.
  ///
  /// The same template claimed again, as a test that declares it twice
  /// does, passes. Throws an [ArgumentError] when another template starts
  /// with [head], since the keys of the two could meet.
  @internal
  static void claim(String head, String template) {
    final claimed = _state.roots.putIfAbsent(head, () => template);
    if (claimed != template) {
      throw ArgumentError.value(
        template,
        'template',
        'starts like another bucket, "$claimed"',
      );
    }
  }

  /// Opens the buckets at [url], and registers the index migration.
  ///
  /// [publicUrl], from `PUBLIC_BUCKET_URL`, is where public objects are
  /// read from when the bucket is behind a domain or a CDN; it is required
  /// on the VPS, where the bucket address is internal. Both buckets are
  /// read once, which checks that they answer before the server accepts
  /// anything.
  ///
  /// Throws a [ConfigurationError] when [url] or [publicUrl] is not usable,
  /// and a [StateError] when a bucket does not answer.
  static Future<void> open(String url, {String? publicUrl}) => openWith(
    storeFor(BucketUrl.parse(url)),
    publicBase: switch (publicUrl) {
      null || '' => null,
      final raw => _publicBaseOf(raw),
    },
  );

  /// Opens [store], which tests pass directly, with public objects read
  /// from [publicBase] when given.
  ///
  /// Throws a [StateError], once [store] is closed, when a bucket does not
  /// answer.
  static Future<void> openWith(ObjectStore store, {Uri? publicBase}) async {
    try {
      for (final visibility in Visibility.values) {
        await store.get('__probe__', visibility);
      }
    } on Object catch (error) {
      await store.close();
      throw StateError('The buckets did not answer at start-up: $error');
    }
    _state.store = store;
    _state.publicBase = publicBase;
    registerTables();
    _log.info('opened', fields: {'public_base': '${publicBase ?? 'bucket'}'});
  }

  /// Registers the tables of the index of the stored objects and of the uploads
  /// sent in parts under the owner `storage`, once.
  ///
  /// The tables are no migration: `DatabaseCapability.migrate` creates them at
  /// each start, before the migrations of the project, with statements of the
  /// kit that leave a database holding them as it is. The index is compared
  /// with the database once created. The opening of this capability calls it,
  /// and so does the database program of `scribe_cli`. A second call does
  /// nothing.
  ///
  /// ```dart
  /// BucketCapability.registerTables();
  /// ```
  static void registerTables() => Migrations.registerOwn(
    'storage',
    tables: [indexedObjectTable.schema],
  );

  /// The store [url] names.
  static ObjectStore storeFor(BucketUrl url) => switch (url) {
    S3BucketUrl() => S3ObjectStore(url),
    GcsBucketUrl() => GcsObjectStore(url),
  };

  /// The store, once opened.
  ///
  /// Throws a [BindingError] before [open].
  static ObjectStore get store =>
      _state.store ?? (throw BindingError('bucket', 'BucketCapability.open'));

  /// The public address of the object at [key], without a version.
  static Uri publicUrl(String key) => switch (_state.publicBase) {
    final base? => base.replace(path: '${base.path}/$key'),
    null => store.publicUrl(key),
  };

  /// The object of the index row [row], with its public address, versioned
  /// by its checksum, or without one when it is private.
  static StoredObject addressed(IndexedObject row) => StoredObject.of(
    row,
    url: row.visibility == Visibility.public
        ? publicUrl(
            row.key,
          ).replace(queryParameters: {'v': row.checksum.substring(0, 12)})
        : null,
  );

  /// Walks one slice of the bucket of [bucket] after [after] against the
  /// index, and reports the objects no row knows once older than [grace]
  /// and the rows whose object is gone, without removing either.
  ///
  /// The bytes of an upload whose index refused the row stay by design,
  /// and so does a row whose removal stopped between the bytes and the
  /// row; nothing else finds them. An object no row knows may also be a
  /// file sent after the moment a database was restored to, so a step
  /// never removes it: [removeOrphans] does, for the keys a person chose
  /// from [Reconciliation.orphans]. A step reads at most [limit] objects,
  /// from 1 to 1000, and as many rows, and answers where the next one
  /// starts ([Reconciliation.next]); [grace] covers the uploads and
  /// removals in flight. Steps may run at once, on several instances. The
  /// cron [reconciliation] chains the steps; a project calls this for a
  /// walk of its own, to list the orphans of a bucket.
  ///
  /// Throws a [StateError] when the store cannot list its buckets, as a
  /// store a project wrote cannot.
  ///
  /// ```dart
  /// final step = await BucketCapability.reconcile(Visibility.public);
  /// print('${step.orphans.length} orphans, ${step.missing.length} missing');
  /// ```
  static Future<Reconciliation> reconcile(
    Visibility bucket, {
    String after = '',
    int limit = 1000,
    Duration grace = const Duration(hours: 1),
  }) {
    RangeError.checkValueInInterval(limit, 1, 1000, 'limit');
    return switch (store) {
      final CheckedObjectStore checked => reconcileSlice(
        checked,
        bucket,
        after: after,
        limit: limit,
        grace: grace,
      ),
      _ => throw StateError('This store cannot list its buckets.'),
    };
  }

  /// Removes from the bucket of [bucket] the objects of [keys], 1000 at
  /// most, that no index row of this bucket knows, and answers the keys
  /// it removed.
  ///
  /// It is the decision [reconcile] leaves to a person: once the orphans a
  /// walk reported are known to be the leftovers of failed uploads, and
  /// not files sent after the moment the database was restored to, this
  /// removes them for good. Each key is checked against the index again,
  /// so a key uploaded since the walk keeps its object, and nothing is
  /// removed while the whole index is empty.
  ///
  /// Throws a [RangeError] for more than 1000 keys.
  ///
  /// ```dart
  /// final step = await BucketCapability.reconcile(Visibility.public);
  /// await BucketCapability.removeOrphans(Visibility.public, step.orphans);
  /// ```
  static Future<List<String>> removeOrphans(
    Visibility bucket,
    List<String> keys,
  ) {
    RangeError.checkValueInInterval(keys.length, 0, 1000, 'keys');
    return removeOrphanKeys(store, bucket, keys);
  }

  /// The periodic task that walks both buckets against the index, one
  /// slice of each every five minutes, named `bucket-reconcile`.
  ///
  /// None of it is needed to serve a file; it counts, in the journal, the
  /// bytes no row knows, which would be billed and, in the public bucket,
  /// served forever, and the rows whose file is gone, and removes nothing
  /// ([reconcile]). Where each walk stands is kept in the cache store,
  /// under `bucket:reconcile:public` and `bucket:reconcile:private`, since
  /// every instance may run the next slice; a lost position only starts
  /// the walk over. A slice of a thousand objects every five minutes walks
  /// 288 000 objects of each bucket a day.
  static final CronClient reconciliation = CronClientBuilder('bucket-reconcile')
    ..schedule(Schedule.every(const Duration(minutes: 5)))
    ..run((_) => _reconcileBoth());

  /// Closes the store; nothing before [open].
  ///
  /// `closeOnSignal` calls it once the queues stopped, since their last
  /// jobs may still read a file, such as the attachment of an email.
  static Future<void> close() async => _state.store?.close();

  /// Forgets the store and the templates the declarations claimed, for
  /// tests.
  static Future<void> reset() async {
    await _state.store?.close();
    _state = _BucketState();
  }

  /// The work of [reconciliation]: one step in each bucket, from where the
  /// last one stopped.
  static Future<void> _reconcileBoth() async {
    for (final bucket in Visibility.values) {
      final position = 'bucket:reconcile:${bucket.name}';
      final after = await CacheStore.current.get(position) ?? '';
      final step = await reconcile(bucket, after: after);
      await CacheStore.current.set(
        position,
        step.next ?? '',
        const Duration(days: 30),
      );
    }
  }

  /// The address in [raw], without a trailing slash.
  ///
  /// Throws a [ConfigurationError] naming `PUBLIC_BUCKET_URL` unless it is
  /// an http or https address with a host.
  static Uri _publicBaseOf(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !(uri.isScheme('https') || uri.isScheme('http')) ||
        uri.host.isEmpty) {
      throw ConfigurationError.invalid(
        'PUBLIC_BUCKET_URL',
        'an http(s) address',
      );
    }
    return uri.replace(path: uri.path.replaceFirst(RegExp(r'/+$'), ''));
  }
}

/// What [BucketCapability] holds between calls: the store, the address of
/// its public objects and the folders the buckets claimed.
final class _BucketState {
  /// The store [BucketCapability.open] opened, or null before it runs.
  ObjectStore? store;

  /// Where public objects are read from, from `PUBLIC_BUCKET_URL`, or null
  /// to read them from the bucket.
  Uri? publicBase;

  /// The template each declaration claimed, by its first segment, which no
  /// two declarations share.
  final Map<String, String> roots = {};
}
