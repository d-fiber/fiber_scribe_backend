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

import 'dart:math';
import 'dart:typed_data';

import 'package:engine/kit.dart' as kit;
import 'package:meta/meta.dart';

import '../../../clients/cloud/signing/payload_hash.dart';
import '../../../process/logging/logger.dart';
import '../../../types/values/size.dart';
import 'content/file_type.dart';
import 'index/object_index.dart';
import 'index/stored_object.dart';
import 'object_store.dart';
import 'object_writes.dart';
import 'upload_refusals.dart';
import 'upload_result.dart';
import 'visibility.dart';

/// The journal of `storage`, which names an upload in parts that could not
/// be abandoned.
const Logger _log = Logger('bucket');

/// One run of `BucketClient.uploadStream` on a store that writes in parts:
/// the bytes cut into parts as they arrive, the last full part held back
/// until more arrive, and the hash of the whole computed on the way.
///
/// Holding a part back is what lets the last part be the one that
/// completes the upload, and a file no larger than one part be written in
/// one call, without knowing the size in advance. The upload in parts opens
/// once a second part fills, or once the stream ends after a full first
/// part.
@internal
final class StreamedUpload {
  /// A run that writes at [_path] in the bucket of [visibility], through
  /// [_store], a file of [type] of at most [maxSize], announced as [length]
  /// bytes, or of a size not announced when it is null, its metadata
  /// removed by [cleaner] unless it is null.
  StreamedUpload(
    this._store,
    this._path, {
    required FileType type,
    required Visibility visibility,
    required Size maxSize,
    required int? length,
    required kit.MetadataStream? cleaner,
  }) : _type = type,
       _visibility = visibility,
       _maxSize = maxSize,
       _length = length,
       _cleaner = cleaner;

  /// The bucket the file goes to.
  final Visibility _visibility;

  /// The largest the file may be.
  final Size _maxSize;

  /// The store that writes the parts.
  final CheckedObjectStore _store;

  /// The key of the object.
  final ObjectKey _path;

  /// The type the name of the file gave.
  final FileType _type;

  /// The size the sender announced, or null.
  final int? _length;

  /// The removal of the metadata of the file as it streams, or null when
  /// the declaration keeps them or the type holds none.
  final kit.MetadataStream? _cleaner;

  /// The bytes of the part being filled.
  final BytesBuilder _pending = BytesBuilder();

  /// The last full part, sent once more bytes arrive, or null before the
  /// first part is full.
  Uint8List? _held;

  /// The upload in parts, once a second part started.
  PartUpload? _upload;

  /// How many bytes arrived so far.
  int _received = 0;

  /// How many bytes of the cleaned file were written so far, its size once
  /// the stream ends.
  int _stored = 0;

  /// Reads [body] to its end, writes it with [blurHash] as its preview,
  /// and answers what the upload ended as.
  ///
  /// Every early return and every error abandons the upload in parts, so
  /// that only a completed one leaves an object.
  Future<UploadResult> run(Stream<List<int>> body, String? blurHash) async {
    final whole = kit.Sha256Stream();
    final limit = _maxSize;
    var written = false;
    try {
      await for (final chunk in body) {
        _received += chunk.length;
        if (_received > limit.bytes) return TooLarge(limit);
        if (_length case final length? when _received > length) {
          return UploadRefusals.notAsAnnounced;
        }
        final part = _cleaner?.feed(chunk);
        if (_refusalOf(part) case final refusal?) return refusal;
        if (!await _keep(_bytesOf(part, chunk), whole)) {
          return UploadRefusals.notOfType(_type);
        }
      }
      if (_length case final length? when _received != length) {
        return UploadRefusals.notAsAnnounced;
      }
      if (_cleaner case final cleaner?) {
        final part = cleaner.finish();
        if (_refusalOf(part) case final refusal?) return refusal;
        if (!await _keep(_bytesOf(part, const []), whole)) {
          return UploadRefusals.notOfType(_type);
        }
      }
      final checksum = whole.finish();
      final last = _pending.takeBytes();
      final previous = await findObject(_path);
      switch (_held) {
        case null when !_type.matches(last):
          return UploadRefusals.notOfType(_type);
        case null:
          await writeObject(_path, last, checksum: checksum, type: _type, visibility: _visibility);
        case final held:
          final upload = _upload ??= await _open();
          if (last.isEmpty) {
            await upload.complete(held, sha256: await sha256Hex(held));
          } else {
            await upload.send(held, sha256: await sha256Hex(held));
            await upload.complete(last, sha256: await sha256Hex(last));
          }
      }
      written = true;
      return await indexObjectWritten(
        _path,
        previous: previous,
        type: _type,
        size: _stored,
        checksum: checksum,
        blurHash: blurHash,
        visibility: _visibility,
      );
    } finally {
      whole.close();
      _cleaner?.close();
      if (!written) await _abandon();
    }
  }

  /// The refusal of the upload when the cleaner refused the file with
  /// [part]: [TooLarge] for a block larger than the bound of the declaration, and
  /// the refusal of a file whose metadata cannot be removed otherwise; null
  /// when it was not refused.
  UploadResult? _refusalOf(kit.MetadataPart? part) => switch (part) {
    kit.RefusedPart(refusal: kit.MetadataRefusal.tooLarge) => TooLarge(
      _maxSize,
    ),
    kit.RefusedPart() => UploadRefusals.metadataUnreadable,
    _ => null,
  };

  /// The bytes of the cleaned file [part] gave, or [chunk] itself when the
  /// file is not cleaned.
  List<int> _bytesOf(kit.MetadataPart? part, List<int> chunk) => switch (part) {
    kit.CleanedPart(:final bytes) => bytes,
    _ => chunk,
  };

  /// Adds [bytes], the next bytes of the cleaned file, to the hash [whole]
  /// and to the parts; false when the first part is not of the type.
  Future<bool> _keep(List<int> bytes, kit.Sha256Stream whole) {
    _stored += bytes.length;
    whole.add(bytes);
    return _take(bytes);
  }

  /// Adds [chunk] to the parts, sending the part held back each time a
  /// new one fills, and answers false when the first part does not carry
  /// the signature of [_type].
  Future<bool> _take(List<int> chunk) async {
    var offset = 0;
    while (offset < chunk.length) {
      final take = min(
        uploadPartBytes - _pending.length,
        chunk.length - offset,
      );
      _pending.add(
        take == chunk.length ? chunk : chunk.sublist(offset, offset + take),
      );
      offset += take;
      if (_pending.length < uploadPartBytes) continue;
      final part = _pending.takeBytes();
      switch (_held) {
        case null when !_type.matches(part):
          return false;
        case null:
          break;
        case final held:
          final upload = _upload ??= await _open();
          await upload.send(held, sha256: await sha256Hex(held));
      }
      _held = part;
    }
    return true;
  }

  /// Opens the upload in parts in the bucket of the declaration.
  Future<PartUpload> _open() => _store.openUpload(
    _path,
    visibility: _visibility,
    contentType: _type.contentType,
    inline: _type.isShownInline,
  );

  /// Abandons the upload in parts, when one was opened; a failure to
  /// abandon is logged rather than thrown over the reason the upload
  /// stopped, and the provider drops the parts once they expire.
  Future<void> _abandon() async {
    try {
      await _upload?.abort();
    } on Object catch (error) {
      _log.warning(
        'upload not abandoned',
        fields: {'key': _path, 'error': '${error.runtimeType}'},
      );
    }
  }
}
