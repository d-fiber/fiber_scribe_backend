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

import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:engine/kit.dart' as kit;
import 'package:scribe/src/types/errors/refusal.dart';

/// The form a body carries, parsed from its content type.
///
/// [headers] are the headers of the message, [body] reads it as text and
/// [bytes] as a stream; only the one the encoding calls for is used. The
/// reading is the kit's, in `scribe/core`, so that a TypeScript server
/// reads the same fields from the same body: which content type is a form,
/// where its boundary is, how a name is decoded, where a part ends. A
/// multipart body is fed to the kit chunk by chunk, and each part is bound
/// there: its head to 16 KiB, a text field to 1 MiB, and a form to 1000
/// parts; a URL-encoded form holds 1000 names at most. The bytes of a file
/// are kept as the chunks that carried them until the handler reads them,
/// within the bound of the route.
///
/// Throws a [StateError] naming the content type when it is neither
/// `application/x-www-form-urlencoded` nor `multipart/form-data`; a
/// [FormatException] when a multipart body has no boundary, a part has no
/// name, or the body does not follow the format; a [Refusal.tooLarge] when
/// a part or the form is over a bound of the kit, the names of a
/// URL-encoded form included; and, for a URL-encoded
/// body, an [ArgumentError] for an escape that does not read and a
/// [FormatException] for bytes that are not UTF-8.
///
/// ```dart
/// final form = await parseFormData(
///   headers: {'content-type': 'application/x-www-form-urlencoded'},
///   body: () async => 'name=pen&count=2',
///   bytes: () => const Stream.empty(),
/// );
/// form.fields; // {name: pen, count: 2}
/// ```
Future<FormData> parseFormData({
  required Map<String, String> headers,
  required Future<String> Function() body,
  required Stream<List<int>> Function() bytes,
}) async {
  final contentType = headers[HttpHeaders.contentTypeHeader];
  switch (kit.formEncoding(contentType)) {
    case kit.NotAForm(:final mimeType):
      throw StateError('''
Body could not be parsed as form data due to an invalid MIME type.
Expected MIME type: "$_urlEncoded" OR "$_multipart"
Actual MIME type: "$mimeType"
''');
    case kit.UrlEncodedForm():
      return FormData(fields: _urlEncodedFields(await body()), files: {});
    case kit.MultipartWithoutBoundary():
      throw FormatException(
        'A multipart/form-data body needs a boundary in its content type.',
        contentType,
      );
    case kit.MultipartForm(:final parser):
      try {
        return await _MultipartReading(parser).read(bytes());
      } finally {
        parser.close();
      }
  }
}

/// The MIME type of a URL-encoded form.
const _urlEncoded = 'application/x-www-form-urlencoded';

/// The MIME type of a multipart form.
const _multipart = 'multipart/form-data';

/// The fields of [text], a URL-encoded body, as the kit reads them.
///
/// Throws an [ArgumentError] for a character beyond ASCII, a truncated
/// escape or an escape that is not hexadecimal, with the messages of
/// `Uri.splitQueryString`, a [FormatException] for bytes that are not
/// UTF-8, and a [Refusal.tooLarge], a 413, for a form of more than 1000
/// names, whose map would otherwise take as long to fill as a client that
/// picks colliding names wants.
Map<String, String> _urlEncodedFields(String text) {
  switch (kit.readUrlEncoded(text)) {
    case kit.ReadUrlEncoded(:final fields):
      return fields;
    case kit.RefusedUrlEncoded(reason: kit.UrlEncodedRefusal.illegalEncoding):
      throw ArgumentError('Illegal percent encoding in URI');
    case kit.RefusedUrlEncoded(reason: kit.UrlEncodedRefusal.truncated):
      throw ArgumentError('Truncated URI');
    case kit.RefusedUrlEncoded(reason: kit.UrlEncodedRefusal.invalidHex):
      throw ArgumentError('Invalid URL encoding');
    case kit.RefusedUrlEncoded(reason: kit.UrlEncodedRefusal.notUtf8):
      throw const FormatException('The form holds bytes that are not UTF-8.');
    case kit.RefusedUrlEncoded(reason: kit.UrlEncodedRefusal.tooManyFields):
      throw const Refusal.tooLarge('The form holds more than 1000 names.');
  }
}

/// The reading of one multipart body: the fields and files its events
/// give so far.
final class _MultipartReading {
  /// A reading by [_parser].
  _MultipartReading(this._parser);

  /// The parser of the body, in the kit.
  final kit.MultipartParser _parser;

  /// The text fields read so far; a name sent twice keeps its last value.
  final Map<String, String> _fields = {};

  /// The files read so far, by field name, each added at its start.
  final Map<String, UploadedFile> _files = {};

  /// The chunks of the file being read.
  List<Uint8List> _chunks = [];

  /// The form of [bytes], fed to the parser as they arrive.
  ///
  /// Throws what [parseFormData] throws for a multipart body, and any
  /// error of [bytes], such as the [Refusal.tooLarge] of a body over the
  /// bound of its route.
  Future<FormData> read(Stream<List<int>> bytes) async {
    await for (final chunk in bytes) {
      _take(_parser.feed(chunk));
    }
    _take(_parser.finish());
    return FormData(fields: _fields, files: _files);
  }

  /// Adds what [events] complete to this reading.
  ///
  /// A part with a file name is an [UploadedFile] whose chunks are read
  /// when the handler asks for them; any other `form-data` part is a field
  /// decoded as UTF-8; a part that is not `form-data` never reaches here.
  ///
  /// Throws a [FormatException] or a [Refusal.tooLarge] for a refusal.
  void _take(List<kit.FormEvent> events) {
    for (final event in events) {
      switch (event) {
        case kit.FormField(:final name, :final value):
          _fields[name] = value;
        case kit.FormFileStart(
          :final name,
          :final fileName,
          :final contentType,
        ):
          _chunks = [];
          _files[name] = UploadedFile(
            fileName,
            ContentType.parse(contentType ?? 'text/plain'),
            Stream.fromIterable(_chunks),
          );
        case kit.FormFileBytes(:final bytes):
          _chunks.add(bytes);
        case kit.FormFileEnd():
          break;
        case kit.FormRefused(kind: kit.FormRefusal.nameless, :final detail):
          throw FormatException('A form-data part has no name.', detail);
        case kit.FormRefused(kind: kit.FormRefusal.malformed, :final detail):
          throw FormatException(
            'The multipart/form-data body is malformed: $detail.',
          );
        case kit.FormRefused(kind: kit.FormRefusal.overBound, :final detail):
          throw Refusal.tooLarge('The form holds $detail.');
      }
    }
  }
}

/// The fields and files of a form a request or a response carries.
///
/// `Request.formData` returns one. It reads as a map of its [fields],
/// which keeps code written when a form was only a map working; [fields]
/// and [files] say which is which.
///
/// ```dart
/// final form = await context.request.formData();
/// final name = form.fields['name'];
/// final photo = form.files['photo'];
/// ```
class FormData with MapMixin<String, String> {
  /// A form of [fields] and [files], each by field name.
  const FormData({
    required Map<String, String> fields,
    required Map<String, UploadedFile> files,
  }) : _fields = fields,
       _files = files;

  /// The text fields, by name.
  final Map<String, String> _fields;

  /// The files, by field name.
  final Map<String, UploadedFile> _files;

  /// The text fields of this form, by name. The map cannot be modified.
  Map<String, String> get fields => Map.unmodifiable(_fields);

  /// The files of this form, by field name. The map cannot be modified.
  Map<String, UploadedFile> get files => Map.unmodifiable(_files);

  /// The field named [key], or a description of the file of that name.
  @override
  @Deprecated('Use `fields[key]` to retrieve values')
  String? operator [](Object? key) => _fields[key] ?? _files[key]?.toString();

  /// The names of the text fields.
  @override
  @Deprecated('Use `fields.keys` to retrieve field keys')
  Iterable<String> get keys => _fields.keys;

  /// The values of the text fields.
  @override
  @Deprecated('Use `fields.values` to retrieve field values')
  Iterable<String> get values => _fields.values;

  /// Sets the field [key] to [value].
  @override
  @Deprecated('FormData should be immutable')
  void operator []=(String key, String value) => _fields[key] = value;

  /// Removes every text field.
  @override
  @Deprecated('FormData should be immutable')
  void clear() => _fields.clear();

  /// Removes the field [key] and returns its value.
  @override
  @Deprecated('FormData should be immutable')
  String? remove(Object? key) => _fields.remove(key);
}

/// A file sent in a multipart form.
///
/// Its bytes are not read when the form is parsed: [readAsBytes] gathers
/// them, [openRead] streams them, and only one of the two can be called,
/// once.
///
/// ```dart
/// final photo = form.files['photo']!;
/// await File('uploads/${photo.name}').openWrite().addStream(photo.openRead());
/// ```
class UploadedFile {
  /// The file [name] of type [contentType], whose bytes [_byteStream]
  /// produces.
  const UploadedFile(this.name, this.contentType, this._byteStream);

  /// The name the client gave the file, as sent; it is not a safe path.
  final String name;

  /// The type the client declared for the file, `text/plain` when it
  /// declared none.
  final ContentType contentType;

  /// The bytes of the file, as they arrive.
  final Stream<List<int>> _byteStream;

  /// The bytes of this file, gathered in one list.
  Future<List<int>> readAsBytes() async {
    final builder = BytesBuilder(copy: false);
    await _byteStream.forEach(builder.add);
    return builder.takeBytes();
  }

  /// The bytes of this file, as they arrive.
  Stream<List<int>> openRead() => _byteStream;

  @override
  String toString() => '{ name: $name, contentType: $contentType }';
}
