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

import 'package:engine/services.dart' show ObjectStoreHandle;
import 'package:scribe/src/capabilities/storage/bucket/bucket_url.dart';
import 'package:scribe/src/capabilities/storage/bucket/drivers/service_part_upload.dart';
import 'package:scribe/src/capabilities/storage/bucket/drivers/service_resumable.dart';
import 'package:scribe/src/capabilities/storage/bucket/object_store.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/clients/cloud/google/google_api.dart';
import 'package:scribe/src/clients/cloud/google/google_service_account.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/types/values/clock.dart';

/// An [ObjectStore] on Google Cloud Storage, through its JSON API.
///
/// Calls carry the token of the service account of the container, and
/// signed addresses are signed by that same account through IAM: no key
/// file anywhere. The protocol of Cloud Storage, its addresses, its
/// listings, its resumable uploads and its signed addresses, runs in Rust
/// (`scribe/core/services`), the same for every language. Against an emulator, calls
/// carry no token, and a signed address is the plain download address,
/// since the emulator checks no signature.
///
/// `BucketCapability.open` builds one for a `gs://` address.
///
/// ```dart
/// final store = GcsObjectStore(BucketUrl.parse('gs://files') as GcsBucketUrl);
/// await store.signedUrl('users/42/contract', const Duration(minutes: 10));
/// ```
final class GcsObjectStore
    with ServiceResumable
    implements CheckedObjectStore, ResumableObjectStore {
  /// A store on the buckets [url] names.
  ///
  /// [account] gives the token of the container, unless the address names
  /// an emulator; [client] gives up after two minutes by default.
  GcsObjectStore(
    GcsBucketUrl url, {
    GoogleServiceAccount? account,
    CloudClient? client,
  }) : this._(
         url,
         GoogleApi(
           host: 'storage.googleapis.com',
           path: '/',
           emulator: url.emulator,
           account: account,
           client: client ?? CloudClient(timeout: const Duration(minutes: 2)),
         ),
       );

  /// The store of [url] over [_api].
  GcsObjectStore._(GcsBucketUrl url, this._api)
    : _store = ObjectStoreHandle.gcs(
        _api.engine,
        emulator: url.emulator,
        public: url.publicBucket,
        private: url.privateBucket,
      );

  /// The calls to Cloud Storage, which [close] releases.
  final GoogleApi _api;

  /// The store in Rust.
  final ObjectStoreHandle _store;

  @override
  ObjectStoreHandle get serviceStore => _store;

  @override
  bool get signsParts => false;

  /// Stores [bytes] under [key], its metadata and its bytes in one
  /// multipart call.
  @override
  Future<void> put(
    String key,
    Uint8List bytes, {
    required Visibility visibility,
    required String contentType,
    required bool inline,
  }) => cloudCall(
    () => _store.put(
      key,
      bytes,
      now: Clock.now(),
      private: visibility == Visibility.private,
      contentType: contentType,
      inline: inline,
    ),
  );

  /// Stores [bytes] as [put] does: Cloud Storage computes its own checksum,
  /// so [sha256] is not sent.
  @override
  Future<void> putHashed(
    String key,
    Uint8List bytes, {
    required String sha256,
    required Visibility visibility,
    required String contentType,
    required bool inline,
  }) => put(
    key,
    bytes,
    visibility: visibility,
    contentType: contentType,
    inline: inline,
  );

  @override
  Future<Uint8List?> get(String key, Visibility visibility) => cloudCall(
    () => _store.get(
      key,
      now: Clock.now(),
      private: visibility == Visibility.private,
    ),
  );

  @override
  Future<Uint8List?> getAtMost(
    String key,
    Visibility visibility,
    int maxBytes,
  ) => cloudCall(
    () => _store.get(
      key,
      now: Clock.now(),
      private: visibility == Visibility.private,
      maxBytes: maxBytes,
    ),
  );

  /// Removes each of [keys], one after the other; a key already gone is
  /// no failure.
  @override
  Future<void> remove(Iterable<String> keys, Visibility visibility) =>
      cloudCall(
        () => _store.remove(
          keys.toList(),
          now: Clock.now(),
          private: visibility == Visibility.private,
        ),
      );

  @override
  Future<PartUpload> openUpload(
    String key, {
    required Visibility visibility,
    required String contentType,
    required bool inline,
  }) async => ServicePartUpload(
    await cloudCall(
      () => _store.openUpload(
        key,
        now: Clock.now(),
        private: visibility == Visibility.private,
        contentType: contentType,
        inline: inline,
      ),
    ),
  );

  @override
  Future<ObjectListing> listAfter(
    Visibility visibility,
    String after,
    int limit,
  ) async {
    RangeError.checkValueInInterval(limit, 1, 1000, 'limit');
    final page = await cloudCall(
      () => _store.listAfter(
        after,
        now: Clock.now(),
        private: visibility == Visibility.private,
        limit: limit,
      ),
    );
    return ObjectListing([
      for (final (key, modified) in page.objects) ListedObject(key, modified),
    ], isComplete: page.complete);
  }

  @override
  Uri publicUrl(String key) => _store.publicUrl(key);

  /// The address that lets anyone read the private object [key] for
  /// [validity], signed by the account through IAM, or the plain download
  /// address against an emulator.
  @override
  Future<Uri> signedUrl(String key, Duration validity) => cloudCall(
    () => _store.signedUrl(key, now: Clock.now(), validity: validity),
  );

  @override
  Future<void> close() async {
    _api.close();
  }
}
