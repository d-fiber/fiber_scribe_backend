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

import 'package:scribe/src/capabilities/storage/bucket/object_store.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/types/values/clock.dart';

/// An [ObjectStore] held in memory, for the tests of a project.
///
/// Its addresses use the `memory` scheme and cannot be fetched; a signed
/// one carries its expiry, which [readSigned] honours. It keeps resumable
/// uploads too, so a test sends a file in parts to a route `Upload`
/// without a bucket; [openUploads] says how many are still open.
///
/// ```dart
/// await BucketCapability.openWith(MemoryObjectStore());
/// ```
final class MemoryObjectStore implements ResumableObjectStore {
  /// The bytes and the type of each object, by bucket and key.
  final Map<(Visibility, String), (Uint8List, String)> _objects = {};

  /// The parts of each open resumable upload, by its handle, then by the
  /// number of the part.
  final Map<String, Map<int, Uint8List>> _uploads = {};

  /// The number the next resumable upload is named after.
  int _nextUpload = 0;

  /// How many resumable uploads are open: started, neither closed by their
  /// last part nor abandoned.
  int get openUploads => _uploads.length;

  /// The type the object at [key] in the bucket of [visibility] was
  /// written with, or null.
  String? contentTypeOf(String key, Visibility visibility) =>
      _objects[(visibility, key)]?.$2;

  /// The bytes a signed address of this store reads, or null once it has
  /// expired or when nothing is there.
  Uint8List? readSigned(Uri address) {
    final expires = DateTime.parse(address.queryParameters['expires']!);
    if (!Clock.now().isBefore(expires)) return null;
    return _objects[(Visibility.private, address.path.substring(1))]?.$1;
  }

  @override
  Future<void> put(
    String key,
    Uint8List bytes, {
    required Visibility visibility,
    required String contentType,
    required bool inline,
  }) async =>
      _objects[(visibility, key)] = (Uint8List.fromList(bytes), contentType);

  @override
  Future<Uint8List?> get(String key, Visibility visibility) async =>
      _objects[(visibility, key)]?.$1;

  @override
  Future<void> remove(Iterable<String> keys, Visibility visibility) async {
    for (final key in keys) {
      _objects.remove((visibility, key));
    }
  }

  @override
  Uri publicUrl(String key) =>
      Uri(scheme: 'memory', host: 'public', path: '/$key');

  @override
  Future<Uri> signedUrl(String key, Duration validity) async => Uri(
    scheme: 'memory',
    host: 'private',
    path: '/$key',
    queryParameters: {'expires': Clock.now().add(validity).toIso8601String()},
  );

  @override
  Future<String> openResumable(String key) async {
    final handle = '$key#${_nextUpload++}';
    _uploads[handle] = {};
    return handle;
  }

  /// Keeps [part] under its [number], then, once it ends the file, joins
  /// the parts in order into the private object at [key].
  ///
  /// Throws a [StateError] for an upload this store does not hold whose
  /// object does not hold [total] bytes, and for parts that do not follow
  /// each other from 1 or do not add up to [total], as S3 refuses them.
  @override
  Future<void> sendResumable(
    String key,
    String handle,
    Uint8List part, {
    required int number,
    required int offset,
    required int total,
  }) async {
    final parts = _uploads[handle];
    if (parts == null) {
      if (_objects[(Visibility.private, key)]?.$1.length == total) return;
      throw StateError('This store no longer knows the upload $handle.');
    }
    parts[number] = Uint8List.fromList(part);
    if (offset + part.length < total) return;
    final whole = BytesBuilder(copy: false);
    for (var each = 1; each <= parts.length; each++) {
      whole.add(
        parts[each] ?? (throw StateError('The part $each is missing.')),
      );
    }
    if (whole.length != total) {
      throw StateError('The parts hold ${whole.length} bytes of $total.');
    }
    _uploads.remove(handle);
    _objects[(Visibility.private, key)] = (
      whole.takeBytes(),
      'application/octet-stream',
    );
  }

  @override
  Future<void> abortResumable(String key, String handle) async =>
      _uploads.remove(handle);

  @override
  Future<Uint8List?> getRange(
    String key,
    Visibility visibility,
    int start,
    int end,
  ) async {
    final bytes = _objects[(visibility, key)]?.$1;
    if (bytes == null) return null;
    return Uint8List.sublistView(
      bytes,
      start.clamp(0, bytes.length),
      end.clamp(0, bytes.length),
    );
  }

  @override
  Future<void> close() async {}
}
