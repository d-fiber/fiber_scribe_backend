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
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http_parser/http_parser.dart';
import 'package:mime/mime.dart';

/// The `key="value"` pairs of a `Content-Disposition` header.
final _dispositionPair = RegExp('([a-zA-Z0-9-_]+)="(.*?)"');

/// The form a body carries, parsed from its content type.
///
/// [headers] are the headers of the message, [body] reads it as text and
/// [bytes] as a stream; only the one the encoding calls for is used, so a
/// multipart body is never held in memory whole.
///
/// Throws a [StateError] naming the content type when it is neither
/// `application/x-www-form-urlencoded` nor `multipart/form-data`, and a
/// [FormatException] when a multipart body has no boundary or a part has
/// no name.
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
  final encoding = _FormEncoding.of(contentType);
  if (encoding == null) {
    final mimeType = contentType == null
        ? ''
        : ContentType.parse(contentType).mimeType;
    throw StateError('''
Body could not be parsed as form data due to an invalid MIME type.
Expected MIME type: "${_UrlEncodedForm.mimeType}" OR "${_MultipartForm.mimeType}"
Actual MIME type: "$mimeType"
''');
  }
  return encoding.parse(body: body, bytes: bytes);
}

/// How a form is written in a body, which decides how it is read.
sealed class _FormEncoding {
  /// An encoding.
  const _FormEncoding();

  /// The encoding of a body sent with the content type [contentType], or
  /// null when it is not a form.
  static _FormEncoding? of(String? contentType) {
    if (contentType == null) return null;
    return switch (ContentType.parse(contentType).mimeType) {
      _UrlEncodedForm.mimeType => const _UrlEncodedForm(),
      _MultipartForm.mimeType => _MultipartForm(contentType),
      _ => null,
    };
  }

  /// The form of a body, read as text with [body] or as a stream with
  /// [bytes], whichever this encoding needs.
  Future<FormData> parse({
    required Future<String> Function() body,
    required Stream<List<int>> Function() bytes,
  });
}

/// A form sent as `name=value&...`, which holds fields only.
final class _UrlEncodedForm extends _FormEncoding {
  /// The encoding.
  const _UrlEncodedForm();

  /// The MIME type of this encoding.
  static const mimeType = 'application/x-www-form-urlencoded';

  @override
  Future<FormData> parse({
    required Future<String> Function() body,
    required Stream<List<int>> Function() bytes,
  }) async {
    return FormData(fields: Uri.splitQueryString(await body()), files: {});
  }
}

/// A form sent in parts, which can carry files.
final class _MultipartForm extends _FormEncoding {
  /// The encoding of a body sent with the content type [_contentType],
  /// which carries the boundary between parts.
  const _MultipartForm(this._contentType);

  /// The MIME type of this encoding.
  static const mimeType = 'multipart/form-data';

  /// The whole content type, boundary included.
  final String _contentType;

  /// Reads the parts as they arrive: a part with a file name becomes an
  /// [UploadedFile] whose bytes are read when the handler asks for them,
  /// any other part becomes a field decoded as UTF-8. A part that is not
  /// `form-data` is skipped, and a name sent twice keeps its last part.
  @override
  Future<FormData> parse({
    required Future<String> Function() body,
    required Stream<List<int>> Function() bytes,
  }) async {
    final boundary = MediaType.parse(_contentType).parameters['boundary'];
    if (boundary == null) {
      throw FormatException(
        'A multipart/form-data body needs a boundary in its content type.',
        _contentType,
      );
    }
    final fields = <String, String>{};
    final files = <String, UploadedFile>{};
    await for (final part in MimeMultipartTransformer(boundary).bind(bytes())) {
      final disposition = part.headers['content-disposition'];
      if (disposition == null || !disposition.startsWith('form-data;')) {
        continue;
      }
      final values = {
        for (final pair in _dispositionPair.allMatches(disposition))
          pair[1]!: pair[2]!,
      };
      final name = values['name'];
      if (name == null) {
        throw FormatException('A form-data part has no name.', disposition);
      }
      final fileName = values['filename'];
      if (fileName == null) {
        fields[name] = await utf8.decodeStream(part);
      } else {
        files[name] = UploadedFile(
          fileName,
          ContentType.parse(part.headers['content-type'] ?? 'text/plain'),
          part,
        );
      }
    }
    return FormData(fields: fields, files: files);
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
