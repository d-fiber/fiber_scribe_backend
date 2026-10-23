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

import 'dart:typed_data';

import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';

/// The bucket under every declared file: where bytes are written, read,
/// removed and addressed.
///
/// A key is a path such as `users/42/avatar`, made only of unreserved URL
/// characters and slashes, so that no provider reads it differently. There
/// is no listing here: the index in Postgres answers instead, which keeps
/// out of the port the pagination and bounds that each provider imposes
/// differently. Every method may throw a `CloudException` when the bucket
/// cannot be reached.
///
/// `BucketCapability.open` picks the driver from `BUCKET_URL`: `S3ObjectStore` or
/// `GcsObjectStore`, and `MemoryObjectStore` for tests. Every store passes
/// `objectStoreConformity`.
///
/// ```dart
/// await store.put('users/42/avatar', bytes, visibility: Visibility.public, contentType: 'image/png', inline: true);
/// await store.get('users/42/avatar', Visibility.public); // the same bytes
/// ```
abstract interface class ObjectStore {
  /// Writes [bytes] at [key] in the bucket of [visibility], replacing what
  /// was there.
  ///
  /// [inline] says whether a browser shows the object rather than download
  /// it, through `Content-Disposition`.
  Future<void> put(
    String key,
    Uint8List bytes, {
    required Visibility visibility,
    required String contentType,
    required bool inline,
  });

  /// The bytes at [key] in the bucket of [visibility], or null when there
  /// is no object there.
  Future<Uint8List?> get(String key, Visibility visibility);

  /// Removes [keys] from the bucket of [visibility]; a key with no object
  /// is not an error.
  Future<void> remove(Iterable<String> keys, Visibility visibility);

  /// The address anyone reads the public object at [key] from.
  Uri publicUrl(String key);

  /// An address that reads the private object at [key] until [validity]
  /// has passed, seven days at most.
  Future<Uri> signedUrl(String key, Duration validity);

  /// Closes the connections.
  Future<void> close();
}

/// The size of every part of an upload sent in parts but the last, 8 MiB.
///
/// S3 refuses a part under 5 MiB unless it is the last, and Cloud Storage
/// a part that is not a multiple of 256 KiB; 8 MiB is both, and keeps the
/// memory of one upload under two parts, 16 MiB, while a file of the
/// largest size S3 lets an upload have in parts, 10 000 of them, still
/// reaches 80 GB.
const int uploadPartBytes = 8 * 1024 * 1024;

/// An [ObjectStore] that takes what a storage client already knows about a
/// file, the largest size it declared and the SHA-256 it computed for the
/// index, and that writes a large file in parts.
///
/// A client knows the largest file it accepts, so a bucket that answers more
/// than that for one of its keys is not answering with a file the client
/// wrote: a provider gone wrong, or someone else who wrote to the bucket.
/// [getAtMost] cuts and refuses such an answer before it fills the memory
/// of the process, which [ObjectStore.get], bounded only by the limit of
/// the HTTP client, cannot promise for a large file. A client also hashes
/// every upload for its index, and S3 signs the hash of every body it
/// receives: [putHashed] hands the first to the second, which saves a
/// pass over the bytes, 80 ms for 10 MiB.
///
/// A file larger than the memory a request should hold arrives as a stream:
/// [openUpload] writes it in parts of [uploadPartBytes] as they arrive,
/// through the multipart upload of S3 or the resumable upload of Cloud
/// Storage, and an upload given up leaves nothing behind.
///
/// The cloud stores implement it. It stays apart from [ObjectStore], so
/// that a store a project wrote still implements the port; a client reads
/// and writes such a store through [ObjectStore.get] and [ObjectStore.put],
/// and reads a stream sent to it whole, within the size it declared.
///
/// [listAfter] walks a bucket in key order, which only the reconciliation
/// of the bucket with its index uses (`BucketCapability.reconcile`): a
/// declaration lists its files through the index.
///
/// ```dart
/// await store.putHashed('users/42/avatar', bytes, sha256: checksum, visibility: Visibility.public, contentType: 'image/png', inline: true);
/// final bytes = await store.getAtMost('users/42/avatar', Visibility.public, 5 * 1024 * 1024);
/// ```
abstract interface class CheckedObjectStore implements ObjectStore {
  /// The bytes at [key] in the bucket of [visibility], or null when there
  /// is no object there.
  ///
  /// Throws a `CloudRefusal` when the object is larger than [maxBytes].
  Future<Uint8List?> getAtMost(
    String key,
    Visibility visibility,
    int maxBytes,
  );

  /// Writes [bytes] at [key] as [ObjectStore.put] does, given [sha256],
  /// the SHA-256 of [bytes] in lower-case hexadecimal.
  ///
  /// A store that signs the hash of its body uses [sha256] instead of
  /// hashing again; one that does not ignores it. A [sha256] that is not
  /// the hash of [bytes] makes S3 refuse the write.
  Future<void> putHashed(
    String key,
    Uint8List bytes, {
    required String sha256,
    required Visibility visibility,
    required String contentType,
    required bool inline,
  });

  /// The objects of the bucket of [visibility] whose keys come after
  /// [after], in key order, [limit] at most, from 1 to 1000; an empty
  /// [after] starts at the first key.
  ///
  /// Keys are ordered byte by byte, as S3 and Cloud Storage both list
  /// them, and as the index compares its keys. A listing may hold fewer
  /// than [limit] objects and still not be complete.
  Future<ObjectListing> listAfter(
    Visibility visibility,
    String after,
    int limit,
  );

  /// Starts writing the object at [key] in the bucket of [visibility] in
  /// parts, as [ObjectStore.put] would write it whole.
  ///
  /// The object is not readable, and what was at [key] stays, until
  /// [PartUpload.complete].
  Future<PartUpload> openUpload(
    String key, {
    required Visibility visibility,
    required String contentType,
    required bool inline,
  });
}

/// An [ObjectStore] that keeps an upload open from one request to the
/// next, and reads an object a range at a time, which a route `Upload`
/// needs.
///
/// A client that sends a large file in parts loses a part, not the file,
/// when a request fails; the next part may then reach another instance of
/// the server, or the same one after a restart. The upload therefore lives
/// in the store, under the text [openResumable] answers, which any process
/// resumes: the identifier of an upload in parts of S3, or the session of
/// Cloud Storage. The parts wait under their own key of the private bucket
/// until the last one closes the object; the route then reads it back by
/// [getRange], a part at a time, without holding the file.
///
/// The cloud stores and `MemoryObjectStore` implement it; a store a
/// project wrote does not need to, and a route `Upload` refuses to start
/// over it.
///
/// ```dart
/// final handle = await store.openResumable('.uploads/4f2a');
/// await store.sendResumable('.uploads/4f2a', handle, part, number: 1, offset: 0, total: part.length);
/// final head = await store.getRange('.uploads/4f2a', Visibility.private, 0, 1024);
/// ```
abstract interface class ResumableObjectStore implements ObjectStore {
  /// Opens an upload of the private object at [key], and answers the text
  /// that resumes it.
  ///
  /// The object is stored as `application/octet-stream`, downloaded rather
  /// than shown, and is not readable until its last part arrives.
  Future<String> openResumable(String key);

  /// Sends [part], the part numbered [number] from 1 that starts at
  /// [offset] of a file of [total] bytes, to the upload [handle] of [key];
  /// the part that ends the file closes the object.
  ///
  /// A part sent again after its answer was lost replaces itself, and the
  /// last one sent again once the object is closed is no failure. Throws a
  /// [StateError] when the store no longer knows the upload, or holds parts
  /// that do not add up to [total].
  Future<void> sendResumable(
    String key,
    String handle,
    Uint8List part, {
    required int number,
    required int offset,
    required int total,
  });

  /// Abandons the upload [handle] of [key], and the parts it holds; one the
  /// store no longer knows is no failure.
  Future<void> abortResumable(String key, String handle);

  /// The bytes at [key] in the bucket of [visibility] from [start] up to
  /// [end] excluded, at most 16 MiB, or null when there is no object
  /// there; fewer when the object ends sooner.
  Future<Uint8List?> getRange(
    String key,
    Visibility visibility,
    int start,
    int end,
  );
}

/// An object being written in parts by [CheckedObjectStore.openUpload].
///
/// Each part but the last holds [uploadPartBytes] exactly, and the last one
/// at least a byte; a part goes with its SHA-256, which S3 signs. Once
/// [complete] has answered, the object replaces what was at its key; until
/// then [abort] drops every part sent, which the provider would otherwise
/// keep, and bill, for days.
///
/// ```dart
/// final upload = await store.openUpload('videos/42', visibility: Visibility.private, contentType: 'video/mp4', inline: true);
/// try {
///   await upload.send(first, sha256: firstHash);
///   await upload.complete(last, sha256: lastHash);
/// } on Object {
///   await upload.abort();
///   rethrow;
/// }
/// ```
abstract interface class PartUpload {
  /// Sends [part], the next [uploadPartBytes] of the object, whose SHA-256
  /// in lower-case hexadecimal is [sha256].
  Future<void> send(Uint8List part, {required String sha256});

  /// Sends [part], the last of the object, from one byte to
  /// [uploadPartBytes], and makes the object readable at its key.
  Future<void> complete(Uint8List part, {required String sha256});

  /// Drops the parts sent so far; nothing is written at the key.
  ///
  /// An upload already completed or aborted is not an error.
  Future<void> abort();
}

/// One page of the walk of a bucket by [CheckedObjectStore.listAfter].
final class ObjectListing {
  /// The [objects] of a page, the last of the bucket when [isComplete].
  const ObjectListing(this.objects, {required this.isComplete});

  /// The objects of the page, in key order.
  final List<ListedObject> objects;

  /// Whether no object comes after the last of [objects].
  final bool isComplete;
}

/// An object as the listing of its bucket shows it.
final class ListedObject {
  /// The object at [key], last written at [modified].
  const ListedObject(this.key, this.modified);

  /// The key of the object.
  final String key;

  /// When the object was last written, by the clock of the provider.
  final DateTime modified;
}
