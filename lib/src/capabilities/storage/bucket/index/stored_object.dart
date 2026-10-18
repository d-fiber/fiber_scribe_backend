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
import 'package:scribe/src/capabilities/storage/bucket/index/gen/database.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/clients/postgres/codec/json_codec.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The key of a [StoredObject] in its bucket, such as `users/42/avatar`.
extension type const ObjectKey(String value) implements String {}

/// An object as the storage hands it out: its row of `__storage_objects__`,
/// and the address it is read from when it is public.
///
/// The row is what the index holds, an [IndexedObject]; the public [url]
/// is not a column: it is worked out when the object is handed out, from
/// the public address of the bucket and the checksum, and never written to
/// the index, so that moving the bucket behind another domain changes no
/// row.
///
/// ```dart
/// final stored = StoredObject.of(row, url: Uri.parse('https://cdn/avatars/42?v=1f2e'));
/// stored.url; // https://cdn/avatars/42?v=1f2e
/// ```
@immutable
final class StoredObject implements JsonModel {
  /// The object of the index [row], read from [url] when it is public.
  StoredObject.of(IndexedObject row, {this.url})
    : key = row.key,
      visibility = row.visibility,
      contentType = row.contentType,
      byteSize = row.byteSize,
      checksum = row.checksum,
      blurHash = row.blurHash,
      updatedAt = row.updatedAt;

  /// The key of the object in its bucket, such as `users/42/avatar`.
  final ObjectKey key;

  /// The bucket the object lives in.
  final Visibility visibility;

  /// The `Content-Type` the object is served with.
  final String contentType;

  /// The size of the object, in bytes.
  final int byteSize;

  /// The SHA-256 of the bytes, in hexadecimal, which checks a copy from one
  /// bucket to another.
  final String checksum;

  /// The preview the client sent with an image, or null.
  final String? blurHash;

  /// When the object was last written.
  final DateTime updatedAt;

  /// The public address of the object, ending with `?v=` and the start of
  /// its checksum so that a cache never serves the previous version; null
  /// for a private object, read through a signed address.
  final Uri? url;

  /// This object as JSON, the columns of its row without its address.
  @override
  Map<String, Object?> toJson() => {
    'key': key,
    'visibility': visibility.name,
    'content_type': contentType,
    'byte_size': byteSize,
    'checksum': checksum,
    'blur_hash': blurHash,
    'updated_at': pgEncodeTimestamptz(updatedAt),
  };
}
