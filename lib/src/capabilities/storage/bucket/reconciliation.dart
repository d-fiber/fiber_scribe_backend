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

import 'package:scribe/src/capabilities/storage/bucket/index/gen/database.dart';
import 'package:scribe/src/capabilities/storage/bucket/index/object_index.dart';
import 'package:scribe/src/capabilities/storage/bucket/index/stored_object.dart';
import 'package:scribe/src/capabilities/storage/bucket/object_store.dart';
import 'package:scribe/src/capabilities/storage/bucket/uploads/pending_uploads.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The journal of `bucket`, which counts what each step of a
/// reconciliation found and what a removal of orphans removed.
const Logger _log = Logger('bucket');

/// What one step of `BucketCapability.reconcile` found in one bucket, and
/// where the next step starts.
///
/// An upload writes the bytes, then the index row, so an index that
/// refuses the row leaves bytes no row knows; a removal drops the bytes,
/// then the row, so a failure between the two leaves a row that points at
/// nothing. A step walks a slice of the bucket next to the same slice of
/// the index and changes neither: an object no row of this bucket knows,
/// once older than the grace period, is reported in [orphans], and a row
/// whose object is gone in [missing]. Both stay where they are, since a
/// database restored to an earlier point knows none of the files sent
/// since, and only a person can tell such files from the leftovers of a
/// failed upload; `BucketCapability.removeOrphans` removes the orphans a
/// person chose.
///
/// The steps of a whole walk chain through [next], which the cron
/// `bucket-reconcile` keeps between its runs.
///
/// ```dart
/// var step = await BucketCapability.reconcile(Visibility.private);
/// while (step.next case final after?) {
///   step = await BucketCapability.reconcile(Visibility.private, after: after);
/// }
/// ```
final class Reconciliation {
  /// A step that found [orphans] and [missing], and stopped at [next].
  const Reconciliation({
    required this.orphans,
    required this.missing,
    required this.next,
  });

  /// The keys of the objects of the bucket that no index row of this
  /// bucket knows, older than the grace period, in key order and kept in
  /// the bucket.
  final List<String> orphans;

  /// The keys of the index rows of this bucket whose object this step did
  /// not find, kept in the index.
  final List<ObjectKey> missing;

  /// The key the next step starts after, or null once this step reached
  /// the end of the bucket and the next walk starts over.
  final String? next;
}

/// Walks the slice of the bucket of [bucket] in [store] after [after], at
/// most [limit] objects and [limit] index rows, and reports what is no
/// longer indexed and older than [grace] and what is indexed but gone,
/// without removing anything.
///
/// The slice ends at the last object listed, or at the end of the bucket
/// when the listing is complete, and shrinks to the last index row read
/// when the index holds [limit] rows or more in it, so that a step costs
/// one listing and one query, whatever the size of the bucket. Two steps
/// running at once over the same slice report the same keys.
///
/// The parts of an upload sent to a route `Upload` wait under
/// [stagingPrefix], indexed by no row by design, and are never orphans:
/// `PendingUploads` removes them.
///
/// [grace] covers an upload in flight, whose bytes land before its row,
/// and a removal in flight, whose row leaves after its bytes; a row is
/// compared by its `updated_at`, an object by the time its provider wrote
/// it.
///
/// A listing that holds nothing yet is not complete, which a provider may
/// answer, ends the step where it started, for the next one to try again.
Future<Reconciliation> reconcileSlice(
  CheckedObjectStore store,
  Visibility bucket, {
  required String after,
  required int limit,
  required Duration grace,
}) async {
  final listing = await store.listAfter(bucket, after, limit);
  if (!listing.isComplete && listing.objects.isEmpty) {
    return Reconciliation(orphans: const [], missing: const [], next: after);
  }
  var end = listing.isComplete ? null : listing.objects.last.key;
  final rows = await indexedObjectTable
      .where(
        (o) => switch (end) {
          null => o.key.gt(ObjectKey(after)),
          final last => o.key.gt(ObjectKey(after))..key.lte(ObjectKey(last)),
        },
      )
      .order((o) => o.key)
      .limit(limit)
      .get();
  if (rows.length == limit) end = rows.last.key;
  final listed = [
    for (final object in listing.objects)
      if (end == null || object.key.compareTo(end) <= 0) object,
  ];
  final cutoff = Clock.now().subtract(grace);
  final indexed = {for (final row in rows) row.key: row.visibility};
  final keys = {for (final object in listed) object.key};
  final orphans = [
    for (final object in listed)
      if (indexed[object.key] != bucket &&
          !object.modified.isAfter(cutoff) &&
          !object.key.startsWith(stagingPrefix))
        object.key,
  ];
  final missing = [
    for (final row in rows)
      if (row.visibility == bucket &&
          !keys.contains(row.key) &&
          !row.updatedAt.isAfter(cutoff))
        row.key,
  ];
  if (orphans.isNotEmpty || missing.isNotEmpty) {
    _log.warning(
      'reconciled',
      fields: {
        'bucket': bucket.name,
        'orphans': orphans.length,
        'missing': missing.length,
      },
    );
  }
  return Reconciliation(orphans: orphans, missing: missing, next: end);
}

/// Removes from the bucket of [bucket] in [store] the objects of [keys]
/// that no index row of this bucket knows, and answers their keys.
///
/// Each key is checked against the index again, so that a key uploaded
/// since the step that reported it keeps its object. An upload whose
/// bytes are written and whose row is not yet, at the very moment of the
/// removal, loses its bytes, and the next walk reports its row as
/// missing. A key under [stagingPrefix] is never removed: it holds the
/// file of an upload in parts whose route answered a 500, which its client
/// finishes by sending the last part again, and `PendingUploads` removes
/// it once the upload ends or expires. Nothing is removed while the whole
/// index is empty: a server
/// pointed at a fresh database, or at a database restored after the
/// buckets, would otherwise remove every file it is given.
Future<List<String>> removeOrphanKeys(
  ObjectStore store,
  Visibility bucket,
  List<String> keys,
) async {
  if (keys.isEmpty) return const [];
  final rows = await indexedObjectTable
      .where((o) => o.key.isIn([for (final key in keys) ObjectKey(key)]))
      .get();
  final indexed = {
    for (final row in rows)
      if (row.visibility == bucket) row.key,
  };
  final orphans = [
    for (final key in {...keys})
      if (!indexed.contains(key) && !key.startsWith(stagingPrefix)) key,
  ];
  if (orphans.isEmpty) return const [];
  if (rows.isEmpty && (await firstObjectsUnder('', 1)).isEmpty) {
    _log.warning(
      'orphans kept, the index is empty',
      fields: {'bucket': bucket.name, 'kept': orphans.length},
    );
    return const [];
  }
  await store.remove(orphans, bucket);
  _log.warning(
    'orphans removed',
    fields: {'bucket': bucket.name, 'removed': orphans.length},
  );
  return orphans;
}
