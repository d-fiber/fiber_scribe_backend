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
/// one carries its expiry, which [readSigned] honours.
///
/// ```dart
/// await BucketCapability.openWith(MemoryObjectStore());
/// ```
final class MemoryObjectStore implements ObjectStore {
  /// The bytes and the type of each object, by bucket and key.
  final Map<(Visibility, String), (Uint8List, String)> _objects = {};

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
  Future<void> close() async {}
}
