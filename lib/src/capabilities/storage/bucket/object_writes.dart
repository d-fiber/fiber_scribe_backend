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

/// What an upload leaves once its bytes are checked: the object in its
/// bucket, then its row in the index, the same for a file read whole and
/// one streamed in parts.
library;

import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../../../clients/postgres/table/write/write_result.dart';
import '../../../types/values/clock.dart';
import 'bucket_capability.dart';
import 'content/file_type.dart';
import 'index/gen/database.dart';
import 'index/object_index.dart';
import 'index/stored_object.dart';
import 'object_store.dart';
import 'upload_result.dart';
import 'visibility.dart';

/// Writes [bytes] of [type] at [path] in the bucket of [visibility],
/// handing [checksum], their SHA-256, to a store that signs it rather than
/// hash them again.
@internal
Future<void> writeObject(
  ObjectKey path,
  Uint8List bytes, {
  required String checksum,
  required FileType type,
  required Visibility visibility,
}) => switch (BucketCapability.store) {
  final CheckedObjectStore store => store.putHashed(
    path,
    bytes,
    sha256: checksum,
    visibility: visibility,
    contentType: type.contentType,
    inline: type.isShownInline,
  ),
  final store => store.put(
    path,
    bytes,
    visibility: visibility,
    contentType: type.contentType,
    inline: type.isShownInline,
  ),
};

/// Writes the index row of the object at [path] in the bucket of
/// [visibility], of [type], [size] bytes and [checksum], then removes the
/// object [previous] left in the other bucket, and answers the object
/// stored.
///
/// Throws a [StateError] when the index refuses the row: the bytes stay.
@internal
Future<UploadResult> indexObjectWritten(
  ObjectKey path, {
  required IndexedObject? previous,
  required FileType type,
  required int size,
  required String checksum,
  required String? blurHash,
  required Visibility visibility,
}) async {
  final draft = IndexedObjectDraft(
    key: path,
    visibility: visibility,
    contentType: type.contentType,
    byteSize: size,
    checksum: checksum,
    blurHash: blurHash,
    updatedAt: Clock.now(),
  );
  final object = switch (await indexObject(draft)) {
    Written(:final value) => value,
    Rejected(:final refusal) => throw StateError(
      'The index refused $path: ${refusal.message}',
    ),
  };
  if (previous != null && previous.visibility != visibility) {
    await BucketCapability.store.remove([path], previous.visibility);
  }
  return Stored(BucketCapability.addressed(object));
}
