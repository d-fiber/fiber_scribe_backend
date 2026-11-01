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

part of '../../runtime.dart';

/// The base of a class answering `POST` with a file sent in parts, and the
/// data of type [T] the client sends beside it.
///
/// A file of a gigabyte sent in one request is lost whole when a phone
/// changes network halfway, and the person sees no progress while it goes.
/// An [Upload] takes the file in parts of 8 MiB (`uploadChunkBytes`): a
/// lost request costs one part, the client asks where the server stands and
/// goes on, from any instance and after a restart of the app, and each
/// acknowledged part moves its progress bar. The parts go straight into the
/// private bucket as one resumable upload of the store, so the server never
/// holds more than a part of the file; the route sees the file once whole.
///
/// Every request goes to the path of the route, by `POST`, and the generated
/// SDK writes them: the first carries `{"name", "size", "data"}` in JSON,
/// which [start] may refuse before a byte of the file is sent, and is
/// answered 201 with `{"upload", "offset", "chunkSize", "expiresAt"}`; each
/// part then carries the token in `Upload-Id` and where it starts in
/// `Upload-Offset`, and is answered `{"offset"}`, the bytes held; the last
/// part is answered by [call]. `Upload-Id` alone answers where the upload
/// stands, and with `Upload-Cancel` abandons it. The token belongs to the
/// path and to the account that started the upload, and an upload no part
/// reaches for a day is swept.
///
/// [call] receives the file in [UploadContext.file], its name, its size and
/// its bytes as a stream, and the data in [RequestContext.body], decoded as
/// a body is: null for a nullable [T] when the client sent none. A route
/// usually stores the file through a declaration of the bucket, which
/// checks its type and strips its metadata; the parts the upload left are
/// removed once [call] answers below 500, and kept after a 500, so that the
/// client sending the last part again runs [call] again without sending
/// the file again.
///
/// ```dart
/// class VideoUpload extends Upload<VideoNote?> {
///   @override
///   int get maxFileBytes => Bucket.videos.maxSize.bytes;
///
///   @override
///   Future<Result<StoredObject>> call(UploadContext<VideoNote?> context) async {
///     final file = context.file;
///     switch (await Bucket.videos.uploadStream(file.bytes(), [context.account!.id], filename: file.name, length: file.size)) {
///       case Stored(:final object):
///         return Ok(object, status: 201);
///       case TooLarge(:final limit):
///         return Failure(Refusal.tooLarge('The video is larger than $limit.'));
///       case UploadRejected(:final reason):
///         return Failure(Refusal.invalid(reason, field: 'name'));
///     }
///   }
/// }
/// ```
abstract class Upload<T> extends Endpoint<T> {
  /// An upload endpoint.
  const Upload();

  /// The largest first request, the name, the size and the data, 1 MiB.
  static const int _maxStartBytes = 1 << 20;

  @override
  HttpMethod get method => HttpMethod.post;

  /// The largest body of one request, a part of 8 MiB, fixed by the kit:
  /// the size of a part is part of the protocol every client follows.
  @override
  @nonVirtual
  int get maxBodyBytes => uploadChunkBytes;

  /// The longest a part may take to arrive, two minutes unless a route
  /// overrides it: 8 MiB over a link of 560 kilobits a second.
  @override
  Duration get bodyTimeout => const Duration(minutes: 2);

  /// The longest a request may take, five minutes unless a route overrides
  /// it: the last part runs [call], which reads the whole file, so a route
  /// that stores files of several gigabytes raises it.
  @override
  Duration? get deadline => const Duration(minutes: 5);

  /// The largest file this route takes, in bytes, a gibibyte unless a route
  /// overrides it, refused with a 413 at the start, before a part is sent.
  ///
  /// It is at least one byte and at most 80 GiB (`uploadMaxFileBytes`), the
  /// 10 000 parts of S3; `Endpoints` throws an [ArgumentError] otherwise.
  int get maxFileBytes => 1 << 30;

  /// Checks the start of an upload before any part is sent, and throws a
  /// [Refusal] to turn it down, once the kit accepted its name and its
  /// size; it accepts every start unless a route overrides it.
  ///
  /// The file is not there yet: [UploadStartContext] gives its name, its
  /// size and the data. A route refuses here what it would refuse once the
  /// file arrived, a todo that does not exist or a file of the wrong kind,
  /// so the client does not send gigabytes for nothing.
  ///
  /// ```dart
  /// @override
  /// Future<void> start(UploadStartContext<void> context) => todoIn(context);
  /// ```
  FutureOr<void> start(UploadStartContext<T> context) {}

  /// Answers the last part of an upload, the file whole in
  /// [UploadContext.file] and the data in [RequestContext.body].
  ///
  /// A [Refusal] thrown from here, or from anything it calls, answers like
  /// a [Failure] of it; any other exception is a 500, which keeps the file
  /// for the client to send the last part again.
  FutureOr<Result> call(UploadContext<T> context);

  /// Checks the settings of this route, as `Endpoints` builds.
  ///
  /// Throws an [ArgumentError] when [maxFileBytes] is outside 1 to
  /// `uploadMaxFileBytes`.
  void _check() {
    RangeError.checkValueInInterval(
      maxFileBytes,
      1,
      uploadMaxFileBytes,
      '$runtimeType.maxFileBytes',
    );
  }

  /// Answers one request of an upload: its start, a part, its state or its
  /// cancellation, as its headers say.
  @override
  Future<Result> _run(RequestContext context) async {
    final token = context.header('upload-id');
    if (token == null) return _start(context);
    final uploads = PendingUploads.current;
    final upload = await uploads.find(
      token,
      path: context.path,
      account: context.account?.id,
    );
    if (context.header('upload-cancel') != null) {
      await uploads.cancel(upload);
      return const Ok(null, status: 204);
    }
    final offset = context.header('upload-offset');
    if (offset == null) {
      return Ok({
        'offset': upload.received,
        'size': upload.byteSize,
        'chunkSize': uploadChunkBytes,
        'expiresAt': upload.expiresAt.toUtc().toIso8601String(),
      });
    }
    final start =
        int.tryParse(offset) ??
        (throw const Refusal.invalid(
          'Expected the offset of the part in Upload-Offset.',
          field: 'offset',
        ));
    final builder = BytesBuilder(copy: false);
    await context.request.bytes().forEach(builder.add);
    switch (await uploads.receive(
      upload,
      offset: start,
      part: builder.takeBytes(),
    )) {
      case UploadPartial(:final received):
        return Ok({'offset': received});
      case UploadComplete(:final upload):
        return _finish(context, uploads, upload);
    }
  }

  /// Opens the upload the first request of [context] describes, once
  /// [start] accepted it.
  ///
  /// The answer carries the token of the upload, which proves every next
  /// part, so it is marked `Cache-Control: no-store`: no cache keeps it,
  /// and an `Idempotency-Key` never keeps nor replays it.
  ///
  /// Throws a [Refusal.invalid] for a body that is not an object with a
  /// `name` and a `size`, whose `data` is not a [T], or that nests deeper
  /// than 128 levels or holds an object of more than 1000 members
  /// ([_checkJsonShape]), and a [Refusal.tooLarge] for a body over 1 MiB.
  Future<Result> _start(RequestContext context) async {
    final text = await context.request.body();
    if (utf8.encode(text).length > _maxStartBytes) {
      throw const Refusal.tooLarge(
        'The start of an upload holds at most 1 MiB.',
      );
    }
    _checkJsonShape(text);
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw const Refusal.invalid('Expected a JSON body.');
    }
    if (json is! Map<String, Object?>) {
      throw const Refusal.invalid('Expected an object with a name and a size.');
    }
    final name = switch (json['name']) {
      final String name => name,
      _ => throw const Refusal.invalid(
        'Expected the name of the file.',
        field: 'name',
      ),
    };
    final size = switch (json['size']) {
      final int size => size,
      _ => throw const Refusal.invalid(
        'Expected the size of the file in bytes.',
        field: 'size',
      ),
    };
    final data = json['data'];
    final uploads = PendingUploads.current
      ..checkStart(name, size, maxFileBytes: maxFileBytes);
    await start(
      UploadStartContext(context, _dataOf(data), name: name, size: size),
    );
    final started = await uploads.start(
      path: context.path,
      account: context.account?.id,
      name: name,
      size: size,
      data: data == null ? null : jsonEncode(data),
    );
    return Ok(
      {
        'upload': started.token,
        'offset': 0,
        'chunkSize': uploadChunkBytes,
        'expiresAt': started.expiresAt.toUtc().toIso8601String(),
      },
      status: 201,
      headers: const {HttpHeaders.cacheControlHeader: 'no-store'},
    );
  }

  /// The answer of [call] to the last part of [upload], after which the
  /// file is removed unless [call] failed with a 500.
  ///
  /// A removal that fails is written to the journal rather than answered:
  /// the route did its work, and the sweep of expired uploads takes the
  /// file later.
  Future<Result> _finish(
    RequestContext context,
    PendingUploads uploads,
    PendingUpload upload,
  ) async {
    final file = ReceivedFile(
      upload.name,
      upload.byteSize,
      () => uploads.bytesOf(upload),
    );
    final data = _dataOf(switch (upload.data) {
      null => null,
      final text => jsonDecode(text),
    });
    Response response;
    try {
      final result = await call(UploadContext(context, data, file));
      response = result.toResponse();
    } on Refusal catch (refusal) {
      response = Failure(refusal).toResponse();
    }
    if (response.statusCode < 500) {
      try {
        await uploads.finish(upload);
      } on Object catch (error) {
        _uploadLog.warning(
          'finished upload not removed',
          fields: {'upload': upload.id, 'error': '$error'},
        );
      }
    }
    return response;
  }

  /// [json], the data a client sent beside its file, as a [T]: null for a
  /// `void` route, and for a nullable [T] when the client sent none.
  ///
  /// Throws a [Refusal.invalid] naming `data` when a [T] that is not
  /// nullable gets none, or the data is not a [T].
  T _dataOf(Object? json) {
    if (T == _typeOf<void>()) return null as T;
    if (json == null) {
      if (null is T) return null as T;
      throw const Refusal.invalid(
        'Expected data beside the file.',
        field: 'data',
      );
    }
    try {
      return _fromJson<T>(json);
    } on Refusal catch (refusal) {
      throw Refusal.invalid(refusal.message, field: 'data');
    }
  }
}

/// The journal of the routes [Upload].
const Logger _uploadLog = Logger('http:upload');

/// A file an [Upload] received: its name, its size, and its bytes, read
/// from the store as a stream.
///
/// The name is the one the client sent, 1 to 255 characters without a
/// slash, which a declaration of the bucket reads the extension of; the
/// size is what the client announced and the store holds, checked part by
/// part. [bytes] reads the file again at each call, so a route that needs
/// two passes takes two streams.
///
/// ```dart
/// final result = await Bucket.videos.uploadStream(file.bytes(), [id], filename: file.name, length: file.size);
/// ```
final class ReceivedFile {
  /// The file [name] of [size] bytes, whose bytes [_read] streams.
  ReceivedFile(this.name, this.size, this._read);

  /// The file [name] whose bytes are [bytes], for a test.
  ReceivedFile.fromBytes(String name, List<int> bytes)
    : this(name, bytes.length, () => Stream.value(bytes));

  /// The name of the file, as the client sent it.
  final String name;

  /// The size of the file, in bytes.
  final int size;

  /// Streams the bytes of the file.
  final Stream<List<int>> Function() _read;

  /// The bytes of the file, a part at a time.
  Stream<List<int>> bytes() => _read();
}

/// What [Upload.start] receives before any part is sent: the request, its
/// path parameters, the values middleware provided, the data in [body],
/// and the [name] and [size] of the file to come.
///
/// ```dart
/// @override
/// void start(UploadStartContext<void> context) {
///   if (!context.name.endsWith('.mp4')) throw const Refusal.invalid('Expected an MP4.', field: 'name');
/// }
/// ```
final class UploadStartContext<T> extends _DecodedContext<T> {
  /// The context of a request, wrapped, that starts an upload of [size]
  /// bytes named [name] with the data [body].
  UploadStartContext(
    super._context,
    super.body, {
    required this.name,
    required this.size,
  });

  /// The name of the file to come, not checked yet.
  final String name;

  /// The size of the file to come, in bytes, not checked yet.
  final int size;
}

/// What [Upload.call] receives once the last part arrived: the request of
/// that part, its path parameters, the values middleware provided, the
/// data sent at the start in [body], and the [file], whole.
///
/// ```dart
/// final file = context.file; // clip.mp4, 52428800 bytes
/// ```
final class UploadContext<T> extends _DecodedContext<T> {
  /// The context of the last request, wrapped, with the data [body] and
  /// [file].
  UploadContext(super._context, super.body, this.file);

  /// The file the parts made.
  final ReceivedFile file;
}
