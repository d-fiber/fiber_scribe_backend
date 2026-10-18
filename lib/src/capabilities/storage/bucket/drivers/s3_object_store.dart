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
import 'dart:typed_data';

import 'package:scribe/src/capabilities/storage/bucket/bucket_url.dart';
import 'package:scribe/src/capabilities/storage/bucket/object_store.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/clients/cloud/aws/aws_api.dart';
import 'package:scribe/src/clients/cloud/aws/aws_credential_chain.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/types/values/clock.dart';

/// An [ObjectStore] on the S3 API: SeaweedFS on the VPS, S3 on AWS.
///
/// With an endpoint the bucket goes in the path, as SeaweedFS expects;
/// without one it goes in the host, as S3 prefers. Requests are signed with
/// the keys of the address, or with the role of the container.
///
/// `BucketCapability.open` builds one for an `s3://` address.
///
/// ```dart
/// final store = S3ObjectStore(
///   BucketUrl.parse('s3://files?region=eu-west-3') as S3BucketUrl,
/// );
/// await store.get('users/42/avatar', Visibility.public);
/// ```
final class S3ObjectStore implements CheckedObjectStore {
  /// A store on the buckets [_url] names.
  ///
  /// [credentials] default to the keys of the address, or to the chain of
  /// the container when it has none; [client] gives up after two minutes
  /// by default.
  S3ObjectStore(
    this._url, {
    AwsCredentialChain? credentials,
    CloudClient? client,
  }) : _api = AwsApi.s3(
         region: _url.region,
         credentials:
             credentials ??
             AwsCredentialChain(
               environment: _url.accessKey == null
                   ? null
                   : {
                       'AWS_ACCESS_KEY_ID': _url.accessKey!,
                       'AWS_SECRET_ACCESS_KEY': _url.secretKey!,
                     },
             ),
         client: client ?? CloudClient(timeout: const Duration(minutes: 2)),
       );

  /// How many removals run at once.
  static const int removals = 8;

  /// One object of a ListObjectsV2 page.
  static final RegExp _contents = RegExp(
    '<Contents>(.*?)</Contents>',
    dotAll: true,
  );

  /// The text of the element [name] in [xml].
  ///
  /// Throws a `CloudRefusal` when S3 left it out.
  static String _field(String xml, String name) =>
      RegExp('<$name>([^<]*)</$name>').firstMatch(xml)?.group(1) ??
      (throw CloudRefusal(200, 'S3 list answered an object without $name'));

  /// The identifier of a multipart upload in the answer that opens it.
  static final RegExp _uploadId = RegExp('<UploadId>([^<]+)</UploadId>');

  /// The address of the buckets.
  final S3BucketUrl _url;

  /// S3 in the region of [_url], every call signed with the keys of the
  /// address or of the container.
  final AwsApi _api;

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

  /// The bytes at [key] in the bucket of [visibility], or null when there
  /// is no object there.
  ///
  /// Throws a `CloudRefusal` when the object is larger than the limit of
  /// the client, 16 MiB by default; [getAtMost] reads a larger one.
  @override
  Future<Uint8List?> get(String key, Visibility visibility) =>
      _get(key, visibility, null);

  @override
  Future<Uint8List?> getAtMost(
    String key,
    Visibility visibility,
    int maxBytes,
  ) => _get(key, visibility, maxBytes);

  @override
  Future<void> remove(Iterable<String> keys, Visibility visibility) async {
    final pending = keys.toList();
    while (pending.isNotEmpty) {
      final batch = pending.take(removals).toList();
      pending.removeRange(0, batch.length);
      await Future.wait([
        for (final key in batch)
          _send('DELETE', _address(_url.bucketOf(visibility), key)).then((
            response,
          ) {
            if (response.status != 404) response.ensureSuccess('S3 remove');
          }),
      ]);
    }
  }

  /// Starts a multipart upload of [key], whose parts [PartUpload.send]
  /// writes, and whose type, disposition and cache rule are given here,
  /// once for the whole object.
  ///
  /// Throws a `CloudRefusal` or a `CloudUnavailable` when S3 does not open
  /// the upload.
  @override
  Future<PartUpload> openUpload(
    String key, {
    required Visibility visibility,
    required String contentType,
    required bool inline,
  }) async {
    final address = _address(_url.bucketOf(visibility), key);
    final response = await _api.send(
      'POST',
      address.replace(queryParameters: {'uploads': ''}),
      headers: {
        'content-type': contentType,
        'content-disposition': inline ? 'inline' : 'attachment',
        'cache-control': visibility.cacheControl,
      },
    );
    response.ensureSuccess('S3 open upload');
    final id = _uploadId.firstMatch(utf8.decode(response.bytes))?.group(1);
    if (id == null) {
      throw CloudRefusal(response.status, 'S3 open upload named no upload');
    }
    return _S3PartUpload(_api, address, id);
  }

  /// Reads one page of ListObjectsV2, with the keys encoded as URLs so that
  /// a key the XML would escape reads back as written.
  @override
  Future<ObjectListing> listAfter(
    Visibility visibility,
    String after,
    int limit,
  ) async {
    RangeError.checkValueInInterval(limit, 1, 1000, 'limit');
    final response = await _api.send(
      'GET',
      _address(_url.bucketOf(visibility), '').replace(
        queryParameters: {
          'list-type': '2',
          'max-keys': '$limit',
          'encoding-type': 'url',
          if (after.isNotEmpty) 'start-after': after,
        },
      ),
    );
    response.ensureSuccess('S3 list');
    final page = utf8.decode(response.bytes);
    return ObjectListing([
      for (final entry in _contents.allMatches(page))
        ListedObject(
          Uri.decodeQueryComponent(_field(entry[1]!, 'Key')),
          DateTime.parse(_field(entry[1]!, 'LastModified')),
        ),
    ], isComplete: !page.contains('<IsTruncated>true</IsTruncated>'));
  }

  @override
  Uri publicUrl(String key) => _address(_url.publicBucket, key);

  @override
  Future<Uri> signedUrl(String key, Duration validity) async =>
      _api.signer.presign(
        method: 'GET',
        uri: _address(_url.privateBucket, key),
        credentials: await _api.credentials(),
        at: Clock.now(),
        expires: validity,
      );

  @override
  Future<void> close() async {
    _api.close();
  }

  /// The address of [key] in [bucket]: in the path below an endpoint, or
  /// in the host for S3 itself.
  Uri _address(String bucket, String key) {
    final endpoint = _url.endpoint;
    if (endpoint == null) {
      return Uri.https('$bucket.s3.${_url.region}.amazonaws.com', '/$key');
    }
    final base = endpoint.path.endsWith('/')
        ? endpoint.path
        : '${endpoint.path}/';
    return endpoint.replace(path: '$base$bucket/$key');
  }

  /// Writes [bytes] at [key], signed over [sha256], or over a hash computed
  /// here when it is null.
  Future<void> _put(
    String key,
    Uint8List bytes,
    String? sha256,
    Visibility visibility,
    String contentType,
    bool inline,
  ) async {
    final response = await _api.send(
      'PUT',
      _address(_url.bucketOf(visibility), key),
      headers: {
        'content-type': contentType,
        'content-disposition': inline ? 'inline' : 'attachment',
        'cache-control': visibility.cacheControl,
      },
      body: bytes,
      payloadHash: sha256,
    );
    response.ensureSuccess('S3 put');
  }

  /// The bytes at [key] in the bucket of [visibility], or null, read up to
  /// [maxBytes] or the limit of the client.
  Future<Uint8List?> _get(
    String key,
    Visibility visibility,
    int? maxBytes,
  ) async {
    final response = await _api.send(
      'GET',
      _address(_url.bucketOf(visibility), key),
      maxBytes: maxBytes,
    );
    if (response.status == 404) return null;
    response.ensureSuccess('S3 get');
    return response.bytes;
  }

  /// The response to [method] on [uri], signed over the SHA-256 of [body].
  Future<CloudResponse> _send(
    String method,
    Uri uri, [
    Uint8List? body,
    Map<String, String> headers = const {},
  ]) => _api.send(method, uri, headers: headers, body: body);
}

/// A multipart upload of S3, opened by [S3ObjectStore.openUpload].
///
/// Each part is a `PUT` of its number and the upload, signed over its
/// SHA-256, and S3 answers its `ETag`, which the completion lists in
/// order. S3 may answer a completion with a 200 whose body is an error,
/// which counts as a failure.
final class _S3PartUpload implements PartUpload {
  /// The upload [_id] of the object at [_address], sent through [_api].
  _S3PartUpload(this._api, this._address, this._id);

  /// The API of the store that opened this upload.
  final AwsApi _api;

  /// The address of the object.
  final Uri _address;

  /// The identifier S3 gave this upload.
  final String _id;

  /// The `ETag` of each part sent, in order.
  final List<String> _tags = [];

  @override
  Future<void> send(Uint8List part, {required String sha256}) async {
    final response = await _api.send(
      'PUT',
      _address.replace(
        queryParameters: {'partNumber': '${_tags.length + 1}', 'uploadId': _id},
      ),
      body: part,
      payloadHash: sha256,
    );
    response.ensureSuccess('S3 upload part');
    final tag = response.headers['etag'];
    if (tag == null) {
      throw CloudRefusal(response.status, 'S3 upload part answered no ETag');
    }
    _tags.add(tag);
  }

  @override
  Future<void> complete(Uint8List part, {required String sha256}) async {
    await send(part, sha256: sha256);
    final body = StringBuffer('<CompleteMultipartUpload>');
    for (final (index, tag) in _tags.indexed) {
      body.write(
        '<Part><PartNumber>${index + 1}</PartNumber>'
        '<ETag>${const HtmlEscape(HtmlEscapeMode.element).convert(tag)}</ETag></Part>',
      );
    }
    body.write('</CompleteMultipartUpload>');
    final response = await _api.send(
      'POST',
      _address.replace(queryParameters: {'uploadId': _id}),
      headers: {'content-type': 'application/xml'},
      body: utf8.encode(body.toString()),
    );
    response.ensureSuccess('S3 complete upload');
    if (utf8.decode(response.bytes, allowMalformed: true).contains('<Error>')) {
      throw const CloudUnavailable('S3 complete upload answered an error');
    }
  }

  @override
  Future<void> abort() async {
    final response = await _api.send(
      'DELETE',
      _address.replace(queryParameters: {'uploadId': _id}),
    );
    if (response.status != 404) response.ensureSuccess('S3 abort upload');
  }
}
