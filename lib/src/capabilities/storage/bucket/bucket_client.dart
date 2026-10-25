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
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:engine/kit.dart' as kit;
import 'package:scribe/src/capabilities/shared/declaration_seal.dart';
import 'package:scribe/src/capabilities/storage/bucket/bucket_capability.dart';
import 'package:scribe/src/capabilities/storage/bucket/content/blur_hash.dart';
import 'package:scribe/src/capabilities/storage/bucket/content/file_metadata.dart';
import 'package:scribe/src/capabilities/storage/bucket/content/file_type.dart';
import 'package:scribe/src/capabilities/storage/bucket/declaration/key_template.dart';
import 'package:scribe/src/capabilities/storage/bucket/index/gen/database.dart';
import 'package:scribe/src/capabilities/storage/bucket/index/object_index.dart';
import 'package:scribe/src/capabilities/storage/bucket/index/stored_object.dart';
import 'package:scribe/src/capabilities/storage/bucket/object_store.dart';
import 'package:scribe/src/capabilities/storage/bucket/upload_result.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/clients/cloud/signing/payload_hash.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/pagination/page.dart';
import 'package:scribe/src/types/pagination/page_request.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/size.dart';

/// The journal of `storage`, which names an upload in parts that could not
/// be abandoned.
const Logger _log = Logger('bucket');

/// One kind of file the project stores: where each one goes, what it may
/// be, how large, and who reads it.
///
/// A file sent by a client is checked before it is kept, its type by its
/// signature and its size against a bound, and indexed in Postgres, so
/// that a copy of the buckets and a dump of the index move a project with
/// its files. A declaration says all of it once: the template of the key,
/// with a `{parameter}` for each part a route fills, whether the files
/// are public or private, and the types and the size it accepts.
///
/// It checks what its declaration announced, the type, the size and the
/// arguments, and nothing about who calls: the route decides whether the
/// caller may touch a file, and passes the arguments it trusts. The
/// arguments fill the parameters of the template in order.
///
/// A project declares it as a top-level function annotated `@storage`,
/// which configures a [BucketClientBuilder] by cascade: the generator of
/// `scribe_cli` writes `Bucket.avatars` in
/// `lib/gen/capabilities/bucket.dart`, typed by the return of the
/// function. No two declarations start with the same first segment, so
/// that no key of one can be the key of another.
///
/// ```dart
/// @storage
/// BucketClient avatars(BucketClientBuilder f) => f
///   ..public('avatars/{userId}')
///   ..accept(const [FileType.png, FileType.jpeg], maxSize: Size.megabytes(5));
///
/// final result = await Bucket.avatars.upload(bytes, [userId], filename: 'me.png');
/// final link = Bucket.avatars.url([userId]);
/// ```
final class BucketClient {
  /// The kind of file named [name], which only [BucketClientBuilder.new]
  /// builds, and which the messages of its errors name.
  BucketClient._(this.name);

  /// The name of the declaration, such as `avatars`.
  final String name;

  /// The template of [BucketClientBuilder.public] or
  /// [BucketClientBuilder.private], or null until one is given.
  KeyTemplate? _template;

  /// How the files are read, given by [BucketClientBuilder.public] or
  /// [BucketClientBuilder.private].
  Visibility? _visibility;

  /// The types of [BucketClientBuilder.accept], or null until it is given.
  List<FileType>? _types;

  /// The bound of [BucketClientBuilder.accept], or null until it is given.
  Size? _maxSize;

  /// Whether [BucketClientBuilder.keepMetadata] was given.
  bool _keepsMetadata = false;

  /// The guard that refuses a setting given twice, or once this
  /// declaration served a call.
  late final DeclarationSeal _seal = DeclarationSeal(
    'bucket',
    name,
    sealed: 'is in use',
  );

  /// Where each file goes, from the root of the bucket.
  ///
  /// Throws a [StateError] before [BucketClientBuilder.public] or
  /// [BucketClientBuilder.private].
  KeyTemplate get template => _template ?? (throw _noTemplate);

  /// How each file is read.
  ///
  /// Throws a [StateError] before [BucketClientBuilder.public] or
  /// [BucketClientBuilder.private].
  Visibility get visibility => _visibility ?? (throw _noTemplate);

  /// The types a file may be.
  ///
  /// Throws a [StateError] before [BucketClientBuilder.accept].
  List<FileType> get types => _types ?? (throw _noTypes);

  /// The largest a file may be.
  ///
  /// Throws a [StateError] before [BucketClientBuilder.accept].
  Size get maxSize => _maxSize ?? (throw _noTypes);

  /// Whether an uploaded image keeps the metadata it came with, false
  /// unless the declaration calls [BucketClientBuilder.keepMetadata].
  bool get keepsMetadata => _keepsMetadata;

  /// Writes [bytes], named [filename] by the sender, at the key [arguments]
  /// give.
  ///
  /// The type comes from the extension of [filename], and the bytes must
  /// carry its signature. An image may carry the [blurHash] its sender
  /// computed. Nothing is written when the answer is [TooLarge] or
  /// [UploadRejected].
  ///
  /// A JPEG, PNG, WebP, HEIC or AVIF image is kept without its metadata,
  /// the place and the date of the photo among them, unless the
  /// declaration calls [BucketClientBuilder.keepMetadata]: the object, its
  /// size and its checksum are those of the cleaned bytes
  /// ([withoutMetadata]). An HEIC or AVIF image whose metadata cannot be
  /// found for sure is refused.
  ///
  /// The bytes are written first, then the index. When the index refuses,
  /// the call throws and the bytes stay: they may have replaced a valid
  /// object, and the next upload brings both back in step. An upload that
  /// changes the visibility of a key removes the object from its former
  /// bucket, where it would otherwise stay readable.
  ///
  /// Throws an [ArgumentError] for [arguments] the template refuses, and a
  /// [StateError] when the index refuses the row.
  ///
  /// ```dart
  /// switch (await Bucket.avatars.upload(bytes, [userId], filename: 'me.png')) {
  ///   case Stored(:final object): return Ok(object);
  ///   case TooLarge() || UploadRejected(): ...
  /// }
  /// ```
  Future<UploadResult> upload(
    Uint8List bytes,
    List<String> arguments, {
    required String filename,
    String? blurHash,
  }) async {
    final path = _keyOf(arguments);
    if (bytes.length > maxSize.bytes) return TooLarge(maxSize);
    final type = FileType.forName(filename, types);
    if (type == null) return _notAccepted;
    if (_refusalOf(type, blurHash) case final refusal?) return refusal;
    if (!type.matches(bytes)) return _notOfType(type);
    final kept = _keepsMetadata ? bytes : await withoutMetadata(type, bytes);
    if (kept == null) return _metadataUnreadable;
    final previous = await findObject(path);
    final checksum = await sha256Hex(kept);
    await _write(path, kept, checksum, type);
    return _index(path, previous, type, kept.length, checksum, blurHash);
  }

  /// Writes the file that [body] streams, named [filename] by the sender,
  /// at the key [arguments] give, as [upload] does, without holding it
  /// whole in memory.
  ///
  /// A route that reads a video of a gigabyte through [upload] holds a
  /// gigabyte per request. Here the bytes go to the bucket in parts of
  /// [uploadPartBytes] as they arrive, through the multipart upload of S3
  /// or the resumable upload of Cloud Storage, and an upload holds at most
  /// two parts, 16 MiB. The checks are those of [upload]: the size against
  /// [maxSize], counted as the bytes arrive, the type by the signature of
  /// the first part, the preview. [length], the size the sender announced,
  /// such as the `Content-Length` of the request, refuses a file too large
  /// before a byte is read, and a body that ends shorter or longer than it
  /// is refused. The SHA-256 of the index is computed as the bytes arrive.
  ///
  /// A file no larger than one part is written in one call. The metadata of
  /// the file are removed as it streams, unless this declaration keeps them
  /// (`keepMetadata`): the kit holds only the blocks that hold metadata,
  /// such as the `moov` box of a video, until they are whole and clean, and
  /// passes the samples as they come, so a video of a gigabyte holds some
  /// hundred kilobytes; a structure that only cleans whole, a TIFF, an HEIC
  /// or a WebP, is held whole within [maxSize]. The checksum and the size of
  /// the index are those of the cleaned file, and [maxSize] and [length]
  /// count the bytes that arrived. Text, whose every byte must be UTF-8, is
  /// read whole, then written as [upload] writes it; a store that cannot
  /// write in parts, such as one a project wrote, reads every file whole the
  /// same way.
  ///
  /// A refusal, or a failure of the stream or of the bucket, abandons the
  /// parts already sent, which the provider would otherwise keep, so that
  /// nothing is written at the key and what was there stays.
  ///
  /// Throws what [upload] throws, and what [body] throws.
  ///
  /// ```dart
  /// final result = await Bucket.videos.uploadStream(
  ///   request.read(),
  ///   [userId, videoId],
  ///   filename: 'holiday.mp4',
  ///   length: request.contentLength,
  /// );
  /// ```
  Future<UploadResult> uploadStream(
    Stream<List<int>> body,
    List<String> arguments, {
    required String filename,
    int? length,
    String? blurHash,
  }) async {
    final path = _keyOf(arguments);
    if (length != null && length > maxSize.bytes) return TooLarge(maxSize);
    final type = FileType.forName(filename, types);
    if (type == null) return _notAccepted;
    if (_refusalOf(type, blurHash) case final refusal?) return refusal;
    final store = BucketCapability.store;
    final readsWhole = type == FileType.text || type == FileType.csv;
    if (store is! CheckedObjectStore || readsWhole) {
      final bytes = await _readWhole(body);
      return switch (bytes) {
        null => TooLarge(maxSize),
        _ when length != null && bytes.length != length => _notAsAnnounced,
        _ => upload(bytes, arguments, filename: filename, blurHash: blurHash),
      };
    }
    final cleaner = _keepsMetadata || !carriesMetadata(type)
        ? null
        : kit.MetadataStream(limit: maxSize.bytes);
    return _StreamedUpload(
      this,
      store,
      path,
      type,
      length,
      cleaner,
    ).run(body, blurHash);
  }

  /// The object at the key [arguments] give, as the index knows it, or
  /// null when nothing was uploaded there.
  Future<StoredObject?> find(List<String> arguments) async {
    final object = await findObject(_keyOf(arguments));
    return object == null ? null : BucketCapability.addressed(object);
  }

  /// The bytes at the key [arguments] give, read from the bucket of its
  /// visibility, or null.
  ///
  /// A cloud store reads at most [maxSize]: an object larger than this
  /// declaration accepts was not written through it, and throws a
  /// `CloudRefusal` before it fills the memory of the process.
  Future<Uint8List?> read(List<String> arguments) {
    final path = _keyOf(arguments);
    return switch (BucketCapability.store) {
      final CheckedObjectStore store => store.getAtMost(
        path,
        visibility,
        maxSize.bytes,
      ),
      final store => store.get(path, visibility),
    };
  }

  /// The public address of the file at the key [arguments] give, without a
  /// version.
  ///
  /// Throws a [StateError] for a private declaration, read through
  /// [signedUrl].
  Uri url(List<String> arguments) {
    if (visibility != Visibility.public) {
      throw StateError(
        '${template.source} is private: hand out a signedUrl instead',
      );
    }
    return BucketCapability.publicUrl(_keyOf(arguments));
  }

  /// An address that reads the private file at the key [arguments] give
  /// until [validity] has passed, seven days at most.
  ///
  /// Throws a [StateError] for a public declaration, read through [url].
  Future<Uri> signedUrl(List<String> arguments, Duration validity) {
    if (visibility != Visibility.private) {
      throw StateError(
        '${template.source} is public: its url needs no signature',
      );
    }
    return BucketCapability.store.signedUrl(_keyOf(arguments), validity);
  }

  /// Removes the file at the key [arguments] give, the bytes first and the
  /// index row after.
  ///
  /// Throws a [StateError] when the index refuses to forget the row.
  Future<void> remove(List<String> arguments) async {
    final path = _keyOf(arguments);
    final object = await findObject(path);
    await BucketCapability.store.remove([
      path,
    ], object?.visibility ?? visibility);
    if (await forgetObjects([path]) case Rejected(:final refusal)) {
      throw StateError('The index refused to forget $path: ${refusal.message}');
    }
  }

  /// The files stored below the first [arguments] of the template, in key
  /// order.
  ///
  /// [arguments] fill the first parameters only, fewer than the template
  /// takes: for `contracts/{userId}/{documentId}`, `['42']` lists every
  /// contract of `42`. The index answers, not the bucket, and the prefix
  /// ends with a slash, so `user_1/` lists neither `userX1/` nor `user_12/`.
  ///
  /// Throws an [ArgumentError] for as many arguments as the template takes,
  /// or more.
  Future<Page<StoredObject>> list(
    List<String> arguments,
    PageRequest request,
  ) async {
    final page = await objectsUnder(_prefixOf(arguments), request);
    return page.map(BucketCapability.addressed);
  }

  /// Removes every file stored below the first [arguments] of the template,
  /// as [list] reads them, and answers how many were removed.
  ///
  /// The bytes go first and the index rows after, so that a failure in
  /// between leaves a row pointing at nothing, which the next removal
  /// clears, rather than a public object still readable once forgotten.
  /// Objects go five hundred at a time. Throws a [StateError] when the
  /// index refuses a removal.
  Future<int> removeAll(List<String> arguments) async {
    final prefix = _prefixOf(arguments);
    var removed = 0;
    while (true) {
      final batch = await firstObjectsUnder(prefix, 500);
      if (batch.isEmpty) return removed;
      for (final visibility in Visibility.values) {
        final keys = [
          for (final o in batch)
            if (o.visibility == visibility) o.key,
        ];
        if (keys.isNotEmpty) {
          await BucketCapability.store.remove(keys, visibility);
        }
      }
      switch (await forgetObjects([for (final o in batch) o.key])) {
        case Written():
          removed += batch.length;
        case Rejected(:final refusal):
          throw StateError('The index refused a removal: ${refusal.message}');
      }
    }
  }

  /// The key [arguments] give, which seals this declaration.
  ObjectKey _keyOf(List<String> arguments) {
    _seal.seal();
    return template.render(arguments);
  }

  /// The prefix the first [arguments] give, which seals this declaration.
  String _prefixOf(List<String> arguments) {
    _seal.seal();
    return template.prefix(arguments);
  }

  /// Writes [bytes] of [type] at [path] in the bucket of this declaration,
  /// handing [checksum], their SHA-256, to a store that signs it rather
  /// than hash them again.
  Future<void> _write(
    ObjectKey path,
    Uint8List bytes,
    String checksum,
    FileType type,
  ) => switch (BucketCapability.store) {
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

  /// Refuses a [blurHash] on a [type] that is not an image, or one that is
  /// not a blurhash; null when there is none or it is valid.
  static UploadRejected? _refusalOf(FileType type, String? blurHash) {
    if (blurHash == null) return null;
    if (type.family != FileFamily.image) {
      return const UploadRejected('Only an image carries a preview.');
    }
    if (!isValidBlurHash(blurHash)) {
      return const UploadRejected('The preview is not a blurhash.');
    }
    return null;
  }

  /// The bytes [body] streams, or null once they pass [maxSize], when the
  /// stream is left unread.
  Future<Uint8List?> _readWhole(Stream<List<int>> body) async {
    final buffer = BytesBuilder();
    await for (final chunk in body) {
      if (chunk.length > maxSize.bytes - buffer.length) return null;
      buffer.add(chunk);
    }
    return buffer.takeBytes();
  }

  /// Writes the index row of the object at [path], of [type], [size] bytes
  /// and [checksum], then removes the object [previous] left in the other
  /// bucket, and answers the object stored.
  ///
  /// Throws a [StateError] when the index refuses the row: the bytes stay.
  Future<UploadResult> _index(
    ObjectKey path,
    IndexedObject? previous,
    FileType type,
    int size,
    String checksum,
    String? blurHash,
  ) async {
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

  /// The refusal of a file whose extension no accepted type claims.
  static const UploadRejected _notAccepted = UploadRejected(
    'This type of file is not accepted here.',
  );

  /// The refusal of a stream that ends shorter or longer than announced.
  static const UploadRejected _notAsAnnounced = UploadRejected(
    'The content is not as long as announced.',
  );

  /// The refusal of a file whose metadata cannot be found for sure, such as
  /// an HEIC whose items do not read, or a video whose GPS track lies before
  /// the `moov` that places it, already sent on when it streams; the file is
  /// refused rather than kept with what it may hold.
  static const UploadRejected _metadataUnreadable = UploadRejected(
    'The metadata of this file cannot be removed, so it is not kept.',
  );

  /// The refusal of a file whose bytes are not of the [type] its name says.
  static UploadRejected _notOfType(FileType type) =>
      UploadRejected('The content is not a ${type.name} file.');

  /// The error of a declaration read without its template.
  StateError get _noTemplate => StateError(
    'The bucket $name has no template: give it one with ..public(...) or '
    '..private(...).',
  );

  /// The error of a declaration read without the types it accepts.
  StateError get _noTypes => StateError(
    'The bucket $name accepts no type: give them with ..accept(...).',
  );
}

/// The rules of one kind of stored file, which its declaration writes by
/// cascade before the first upload: where each file goes and who reads it,
/// with [public] or [private], and what it may be, with [accept], all
/// required.
///
/// Where a file goes and what it may be belong to its declaration, written
/// once where the kind of file is named, not to the route that uploads one:
/// a route that widened the accepted types would let in files every other
/// route trusts to be checked. The declaring function receives this builder
/// and returns it as the [BucketClient] it is, so the member the generator
/// writes, typed by that return, uploads, reads and removes files and
/// offers none of the settings.
///
/// The generated code builds it with the name only. Each setting is given
/// once, and refused once the declaration served a call.
///
/// ```dart
/// @storage
/// BucketClient contracts(BucketClientBuilder f) => f
///   ..private('contracts/{userId}/{documentId}')
///   ..accept(const [FileType.pdf], maxSize: Size.megabytes(20));
/// ```
final class BucketClientBuilder extends BucketClient {
  /// The rules of the kind of file named [name], which the generated code
  /// passes, and which the messages of its errors name.
  BucketClientBuilder(super.name) : super._();

  /// Stores each file at [template], read without a token by anyone who
  /// has its address.
  ///
  /// ```dart
  /// f..public('avatars/{userId}');
  /// ```
  ///
  /// Throws an [ArgumentError] when [template] is malformed or starts like
  /// another declaration, a [DuplicateDeclarationError] when this
  /// declaration has a template already, and a [StateError] once it served
  /// a call.
  void public(String template) => _place(template, Visibility.public);

  /// Stores each file at [template], read only through the signed addresses
  /// of [signedUrl].
  ///
  /// ```dart
  /// f..private('contracts/{userId}/{documentId}');
  /// ```
  ///
  /// Throws as [public] does.
  void private(String template) => _place(template, Visibility.private);

  /// Accepts files of [types] only, each at most [maxSize].
  ///
  /// The type of a file comes from the extension of its name, and its bytes
  /// must carry the signature of that type.
  ///
  /// ```dart
  /// f..accept(const [FileType.pdf], maxSize: Size.megabytes(20));
  /// ```
  ///
  /// Throws an [ArgumentError] when [types] is empty, a
  /// [DuplicateDeclarationError] when this declaration accepts types
  /// already, and a [StateError] once it served a call.
  void accept(List<FileType> types, {required Size maxSize}) {
    _seal.check('accepted types', _types);
    if (types.isEmpty) throw ArgumentError.value(types, 'types', 'is empty');
    _types = List.unmodifiable(types);
    _maxSize = maxSize;
  }

  /// Keeps the metadata of every uploaded image as it came, where the
  /// declaration would otherwise strip it.
  ///
  /// The metadata of a photo says where and when it was taken and on which
  /// device: only a declaration whose files are read by their owner alone,
  /// and that needs them whole, such as the originals of a photo archive,
  /// keeps it.
  ///
  /// ```dart
  /// f..keepMetadata();
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] when given twice, and a
  /// [StateError] once this declaration served a call.
  void keepMetadata() {
    _seal.check('metadata', _keepsMetadata ? true : null);
    _keepsMetadata = true;
  }

  /// Takes [template] and [visibility], once [template] is parsed and its
  /// first segment claimed among the declarations.
  void _place(String template, Visibility visibility) {
    _seal.check('template', _template);
    final parsed = KeyTemplate.parse(template);
    BucketCapability.claim(parsed.segments.first, template);
    _template = parsed;
    _visibility = visibility;
  }
}

/// One run of [BucketClient.uploadStream] on a store that writes in parts:
/// the bytes cut into parts as they arrive, the last full part held back
/// until more arrive, and the hash of the whole computed on the way.
///
/// Holding a part back is what lets the last part be the one that
/// completes the upload, and a file no larger than one part be written in
/// one call, without knowing the size in advance. The upload in parts opens
/// once a second part fills, or once the stream ends after a full first
/// part.
final class _StreamedUpload {
  /// A run that writes at [_path] of [_client], through [_store], a file of
  /// [_type] announced as [_length] bytes, or of a size not announced when
  /// it is null, its metadata removed by [_cleaner] unless it is null.
  _StreamedUpload(
    this._client,
    this._store,
    this._path,
    this._type,
    this._length,
    this._cleaner,
  );

  /// The declaration the file is uploaded through.
  final BucketClient _client;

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
    final digests = <Digest>[];
    final whole = sha256.startChunkedConversion(
      ChunkedConversionSink<Digest>.withCallback(digests.addAll),
    );
    final limit = _client.maxSize;
    var written = false;
    try {
      await for (final chunk in body) {
        _received += chunk.length;
        if (_received > limit.bytes) return TooLarge(limit);
        if (_length case final length? when _received > length) {
          return BucketClient._notAsAnnounced;
        }
        final part = _cleaner?.feed(chunk);
        if (_refusalOf(part) case final refusal?) return refusal;
        if (!await _keep(_bytesOf(part, chunk), whole)) {
          return BucketClient._notOfType(_type);
        }
      }
      if (_length case final length? when _received != length) {
        return BucketClient._notAsAnnounced;
      }
      if (_cleaner case final cleaner?) {
        final part = cleaner.finish();
        if (_refusalOf(part) case final refusal?) return refusal;
        if (!await _keep(_bytesOf(part, const []), whole)) {
          return BucketClient._notOfType(_type);
        }
      }
      whole.close();
      final checksum = digests.single.toString();
      final last = _pending.takeBytes();
      final previous = await findObject(_path);
      switch (_held) {
        case null when !_type.matches(last):
          return BucketClient._notOfType(_type);
        case null:
          await _client._write(_path, last, checksum, _type);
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
      return await _client._index(
        _path,
        previous,
        _type,
        _stored,
        checksum,
        blurHash,
      );
    } finally {
      _cleaner?.close();
      if (!written) await _abandon();
    }
  }

  /// The refusal of the upload when the cleaner refused the file with
  /// [part]: [TooLarge] for a block larger than [BucketClient.maxSize], and
  /// the refusal of a file whose metadata cannot be removed otherwise; null
  /// when it was not refused.
  UploadResult? _refusalOf(kit.MetadataPart? part) => switch (part) {
    kit.RefusedPart(refusal: kit.MetadataRefusal.tooLarge) => TooLarge(
      _client.maxSize,
    ),
    kit.RefusedPart() => BucketClient._metadataUnreadable,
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
  Future<bool> _keep(List<int> bytes, Sink<List<int>> whole) {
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
    visibility: _client.visibility,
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
