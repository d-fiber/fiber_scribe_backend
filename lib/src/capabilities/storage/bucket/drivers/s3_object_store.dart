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
import 'package:scribe/src/clients/cloud/aws/aws_api.dart';
import 'package:scribe/src/clients/cloud/aws/aws_credential_chain.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/types/values/clock.dart';

/// An [ObjectStore] on the S3 API: SeaweedFS on the VPS, S3 on AWS.
///
/// With an endpoint the bucket goes in the path, as SeaweedFS expects;
/// without one it goes in the host, as S3 prefers. Requests are signed with
/// the keys of the address, or with the role of the container. The S3
/// protocol, its addresses, its listings, its uploads in parts and its
/// resumable uploads ([ServiceResumable]), runs in
/// Rust (`scribe/core/services`), the same for every language.
///
/// `BucketCapability.open` builds one for an `s3://` address.
///
/// ```dart
/// final store = S3ObjectStore(
///   BucketUrl.parse('s3://files?region=eu-west-3') as S3BucketUrl,
/// );
/// await store.get('users/42/avatar', Visibility.public);
/// ```
final class S3ObjectStore
    with ServiceResumable
    implements CheckedObjectStore, ResumableObjectStore {
  /// A store on the buckets [url] names.
  ///
  /// [credentials] default to the keys of the address, or to the chain of
  /// the container when it has none; [client] gives up after two minutes
  /// by default.
  S3ObjectStore(
    S3BucketUrl url, {
    AwsCredentialChain? credentials,
    CloudClient? client,
  }) : this._(
         url,
         AwsApi.s3(
           region: url.region,
           credentials:
               credentials ??
               AwsCredentialChain(
                 environment: url.accessKey == null
                     ? null
                     : {
                         'AWS_ACCESS_KEY_ID': url.accessKey!,
                         'AWS_SECRET_ACCESS_KEY': url.secretKey!,
                       },
               ),
           client: client ?? CloudClient(timeout: const Duration(minutes: 2)),
         ),
       );

  /// The store of [url] over [_api].
  S3ObjectStore._(S3BucketUrl url, this._api)
    : _store = ObjectStoreHandle.s3(
        _api.engine,
        region: url.region,
        endpoint: url.endpoint?.toString(),
        public: url.publicBucket,
        private: url.privateBucket,
      );

  /// The signed calls to S3, which [close] releases.
  final AwsApi _api;

  /// The store in Rust.
  final ObjectStoreHandle _store;

  @override
  ObjectStoreHandle get serviceStore => _store;

  @override
  bool get signsParts => true;

  @override
  Future<void> put(
    String key,
    Uint8List bytes, {
    required Visibility visibility,
    required String contentType,
    required bool inline,
  }) => _put(key, bytes, null, visibility, contentType, inline);

  @override
  Future<void> putHashed(
    String key,
    Uint8List bytes, {
    required String sha256,
    required Visibility visibility,
    required String contentType,
    required bool inline,
  }) => _put(key, bytes, sha256, visibility, contentType, inline);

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

  /// Removes each of [keys], eight at a time, so that a batch removes in a
  /// few round trips; a key already gone is no failure.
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

  @override
  Future<Uri> signedUrl(String key, Duration validity) => cloudCall(
    () => _store.signedUrl(key, now: Clock.now(), validity: validity),
  );

  @override
  Future<void> close() async {
    _api.close();
  }

  /// Stores [bytes] under [key], signed over [sha256] when it is given.
  Future<void> _put(
    String key,
    Uint8List bytes,
    String? sha256,
    Visibility visibility,
    String contentType,
    bool inline,
  ) => cloudCall(
    () => _store.put(
      key,
      bytes,
      now: Clock.now(),
      private: visibility == Visibility.private,
      contentType: contentType,
      inline: inline,
      sha256: sha256,
    ),
  );
}
