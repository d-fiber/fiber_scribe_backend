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

import 'package:scribe/src/capabilities/storage/bucket/bucket_url.dart';
import 'package:scribe/src/capabilities/storage/bucket/object_store.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/clients/cloud/google/google_api.dart';
import 'package:scribe/src/clients/cloud/google/google_service_account.dart';
import 'package:scribe/src/clients/cloud/google/google_url_signer.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// An [ObjectStore] on Google Cloud Storage, through its JSON API.
///
/// Calls carry the token of the service account of the container, and
/// signed addresses are signed by that same account through IAM
/// (`GoogleUrlSigner`): no key file anywhere. Against an emulator, calls
/// carry no token, and a signed address is the plain download address,
/// since the emulator checks no signature.
///
/// `BucketCapability.open` builds one for a `gs://` address.
///
/// ```dart
/// final store = GcsObjectStore(BucketUrl.parse('gs://files') as GcsBucketUrl);
/// await store.signedUrl('users/42/contract', const Duration(minutes: 10));
/// ```
final class GcsObjectStore implements CheckedObjectStore {
  /// A store on the buckets [_url] names.
  ///
  /// [account] gives the token of the container, unless the address names
  /// an emulator; [client] gives up after two minutes by default.
  GcsObjectStore(
    this._url, {
    GoogleServiceAccount? account,
    CloudClient? client,
  }) : _api = GoogleApi(
         host: 'storage.googleapis.com',
         path: '/',
         emulator: _url.emulator,
         account: account,
         client: client ?? CloudClient(timeout: const Duration(minutes: 2)),
       );

  /// The address of the buckets.
  final GcsBucketUrl _url;

  /// Cloud Storage itself, or the emulator, which takes no token.
  final GoogleApi _api;

  /// The signer of private addresses, or null against an emulator.
  late final GoogleUrlSigner? _signer = switch (_api.account) {
    final account? => GoogleUrlSigner(account, client: _api.client),
    null => null,
  };

  @override
  Future<void> put(
    String key,
    Uint8List bytes, {
    required Visibility visibility,
    required String contentType,
    required bool inline,
  }) async {
    final boundary = 'fiber-${Identifier.next()}';
    final metadata = _metadataOf(key, visibility, contentType, inline);
    final body = BytesBuilder(copy: false)
      ..add(
        utf8.encode(
          '--$boundary\r\ncontent-type: application/json; charset=utf-8\r\n\r\n'
          '$metadata\r\n--$boundary\r\ncontent-type: $contentType\r\n\r\n',
        ),
      )
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    final response = await _send(
      'POST',
      _api.root.replace(
        path: '/upload/storage/v1/b/${_url.bucketOf(visibility)}/o',
        queryParameters: {'uploadType': 'multipart'},
      ),
      body: body.takeBytes(),
      contentType: 'multipart/related; boundary=$boundary',
    );
    response.ensureSuccess('Cloud Storage put');
  }

  /// Writes [bytes] at [key] as [put] does: Cloud Storage authenticates
  /// the call by its token, not by a hash of its body, so [sha256] is not
  /// needed.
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
    for (final key in keys) {
      final response = await _send(
        'DELETE',
        _object(_url.bucketOf(visibility), key),
      );
      if (response.status != 404) {
        response.ensureSuccess('Cloud Storage remove');
      }
    }
  }

  /// Starts a resumable upload of [key], whose metadata is given here, once
  /// for the whole object.
  ///
  /// Cloud Storage answers the address of the session, which the parts are
  /// sent to; only its path and query are kept, sent to the host of the
  /// API, so that an answer cannot send the bytes elsewhere.
  ///
  /// Throws a `CloudRefusal` or a `CloudUnavailable` when Cloud Storage
  /// does not open the session.
  @override
  Future<PartUpload> openUpload(
    String key, {
    required Visibility visibility,
    required String contentType,
    required bool inline,
  }) async {
    final response = await _send(
      'POST',
      _api.root.replace(
        path: '/upload/storage/v1/b/${_url.bucketOf(visibility)}/o',
        queryParameters: {'uploadType': 'resumable'},
      ),
      body: utf8.encode(_metadataOf(key, visibility, contentType, inline)),
      contentType: 'application/json; charset=utf-8',
    );
    response.ensureSuccess('Cloud Storage open upload');
    final location = Uri.tryParse(response.headers['location'] ?? '');
    if (location == null || location.path.isEmpty) {
      throw CloudRefusal(
        response.status,
        'Cloud Storage open upload named no session',
      );
    }
    return _GcsPartUpload(
      _api,
      _api.root.replace(path: location.path, query: location.query),
    );
  }

  /// Reads one page of the objects of the bucket from [after] on, which
  /// Cloud Storage includes and this listing drops: one more object is
  /// asked for, so that dropping it still leaves [limit].
  @override
  Future<ObjectListing> listAfter(
    Visibility visibility,
    String after,
    int limit,
  ) async {
    RangeError.checkValueInInterval(limit, 1, 1000, 'limit');
    final response = await _send(
      'GET',
      _api.root.replace(
        path: '/storage/v1/b/${_url.bucketOf(visibility)}/o',
        queryParameters: {
          'maxResults': '${after.isEmpty ? limit : limit + 1}',
          if (after.isNotEmpty) 'startOffset': after,
        },
      ),
    );
    response.ensureSuccess('Cloud Storage list');
    final page = response.json! as Map<String, Object?>;
    final items = (page['items'] as List<Object?>?) ?? const [];
    final objects = [
      for (final item in items.cast<Map<String, Object?>>())
        if (item['name'] != after)
          ListedObject(
            item['name']! as String,
            DateTime.parse(item['updated']! as String),
          ),
    ];
    return ObjectListing(
      objects.length > limit ? objects.sublist(0, limit) : objects,
      isComplete: page['nextPageToken'] == null && objects.length <= limit,
    );
  }

  @override
  Uri publicUrl(String key) =>
      _api.root.replace(path: '/${_url.publicBucket}/$key');

  @override
  Future<Uri> signedUrl(String key, Duration validity) async {
    final signer = _signer;
    if (signer == null) {
      return _object(_url.privateBucket, key, media: true);
    }
    return signer.signGet(
      bucket: _url.privateBucket,
      object: key,
      at: Clock.now(),
      expires: validity,
    );
  }

  @override
  Future<void> close() async {
    _api.close();
  }

  /// The address of the object [key] in [bucket] in the JSON API, its
  /// bytes rather than its metadata when [media] is true.
  Uri _object(String bucket, String key, {bool media = false}) => Uri.parse(
    '${_api.root.resolve('/storage/v1/b/$bucket/o/')}${Uri.encodeComponent(key)}'
    '${media ? '?alt=media' : ''}',
  );

  /// The metadata of the object [key], as JSON: its name, its type, how a
  /// browser shows it, and how long a cache keeps it.
  static String _metadataOf(
    String key,
    Visibility visibility,
    String contentType,
    bool inline,
  ) => jsonEncode({
    'name': key,
    'contentType': contentType,
    'contentDisposition': inline ? 'inline' : 'attachment',
    'cacheControl': visibility.cacheControl,
  });

  /// The bytes at [key] in the bucket of [visibility], or null, read up to
  /// [maxBytes] or the limit of the client.
  Future<Uint8List?> _get(
    String key,
    Visibility visibility,
    int? maxBytes,
  ) async {
    final response = await _api.send(
      'GET',
      _object(_url.bucketOf(visibility), key, media: true),
      maxBytes: maxBytes,
    );
    if (response.status == 404) return null;
    response.ensureSuccess('Cloud Storage get');
    return response.bytes;
  }

  /// The response to [method] on [uri], with the token of the account when
  /// there is one.
  Future<CloudResponse> _send(
    String method,
    Uri uri, {
    Uint8List? body,
    String? contentType,
  }) => _api.send(method, uri, body: body, contentType: contentType);
}

/// A resumable upload of Cloud Storage, opened by
/// [GcsObjectStore.openUpload].
///
/// Each part is a `PUT` to the session with the range of bytes it holds,
/// which Cloud Storage answers with a 308 until the last, whose range
/// gives the total size. The session address authorizes the upload by
/// itself; the token of the account goes with it all the same.
final class _GcsPartUpload implements PartUpload {
  /// The session at [_session], sent through [_api].
  _GcsPartUpload(this._api, this._session);

  /// The API of the store that opened this session.
  final GoogleApi _api;

  /// The address of the session.
  final Uri _session;

  /// How many bytes were sent so far.
  int _sent = 0;

  /// Sends [part], which Cloud Storage authenticates by the token of the
  /// session rather than by a hash: [sha256] is not needed.
  @override
  Future<void> send(Uint8List part, {required String sha256}) async {
    final response = await _put(part, '*');
    if (response.status != 308) response.ensureSuccess('Cloud Storage part');
  }

  @override
  Future<void> complete(Uint8List part, {required String sha256}) async {
    final response = await _put(part, '${_sent + part.length}');
    response.ensureSuccess('Cloud Storage complete upload');
  }

  @override
  Future<void> abort() async {
    await _call('DELETE', null, const {});
  }

  /// Sends [part] as the next range of an object of [total] bytes, or of a
  /// size not yet known when [total] is `*`.
  Future<CloudResponse> _put(Uint8List part, String total) async {
    final range = 'bytes $_sent-${_sent + part.length - 1}/$total';
    final response = await _call('PUT', part, {'content-range': range});
    _sent += part.length;
    return response;
  }

  /// The response to [method] on the session, with [body] and [headers],
  /// and the token of the account when there is one.
  Future<CloudResponse> _call(
    String method,
    Uint8List? body,
    Map<String, String> headers,
  ) async {
    final account = _api.account;
    return _api.client.send(
      method,
      _session,
      headers: {
        ...headers,
        if (account != null) 'authorization': 'Bearer ${await account.token()}',
      },
      body: body,
    );
  }
}
