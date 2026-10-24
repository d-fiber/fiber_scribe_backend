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

part of '../runtime.dart';

/// The body of a message as scribe holds it: bytes known in advance, or a
/// stream that arrives, read once either way.
///
/// A route gives a text, bytes or a stream, and the server writes what it
/// was given; a body whose bytes are known says how many there are
/// ([contentLength]), so its headers can announce it ([_framed]), and a
/// text says the charset it was encoded with ([encoding]). The bytes are
/// handed out once, by [read]: a message that read its body and gives it
/// again would send nothing, and a second reader would wait on a stream
/// already listened to. [Request] and [Response] keep the text a first
/// read decoded, so that a middleware can read a body before the route
/// does.
///
/// ```dart
/// final body = _Body('hi');
/// body.contentLength; // 2
/// await body.read().first; // [104, 105]
/// body.read(); // throws a StateError
/// ```
final class _Body {
  /// The body of [body], a [String] encoded with [encoding], UTF-8 when it
  /// is null, a list of bytes, a byte stream, or null for none.
  ///
  /// A text that is plain ASCII keeps no encoding, so that its content type
  /// is left as it was set; one that is not is encoded in UTF-8 and says
  /// so. Throws an [ArgumentError] for a body of another type.
  factory _Body(Object? body, [Encoding? encoding]) {
    switch (body) {
      case null:
        return _Body._(const [], null, null);
      case final String text when encoding == null:
        final bytes = utf8.encode(text);
        return _Body._(bytes, null, _isPlainAscii(bytes, text) ? null : utf8);
      case final String text:
        return _Body._(encoding!.encode(text), null, encoding);
      case final List<int> bytes:
        return _Body._(bytes, null, null);
      case final List<Object?> bytes:
        return _Body._(bytes.cast(), null, null);
      case final Stream<List<int>> stream:
        return _Body._(null, stream, null);
      case final Stream<Object?> stream:
        return _Body._(null, stream.cast(), null);
      default:
        throw ArgumentError(
          'Response body "$body" must be a String or a Stream.',
        );
    }
  }

  /// An empty body that announces no length, the body of the answer to a
  /// `HEAD`, whose headers keep the length GET would send.
  _Body.unannounced() : this._(null, const Stream.empty(), null);

  /// The body of [_bytes], known in advance, or of [_stream], with the
  /// charset [encoding] its text was encoded with.
  _Body._(this._bytes, this._stream, this.encoding)
    : contentLength = _bytes?.length;

  /// The bytes of this body when they are known in advance, until [read]
  /// hands them out.
  List<int>? _bytes;

  /// The stream of this body when its bytes arrive, until [read] hands it
  /// out.
  Stream<List<int>>? _stream;

  /// Whether [read] already handed this body out.
  bool _taken = false;

  /// The charset this body encoded its text with, or null when it is plain
  /// ASCII, bytes or a stream.
  final Encoding? encoding;

  /// The number of bytes of this body when they are known before it is
  /// read, or null for a stream.
  final int? contentLength;

  /// The bytes of this body, as they arrive.
  ///
  /// Throws a [StateError] when this body was read already.
  Stream<List<int>> read() {
    if (_taken) {
      throw StateError(
        "The 'read' method can only be called once on a request or a "
        'response.',
      );
    }
    _taken = true;
    final bytes = _bytes;
    final stream = _stream;
    _bytes = null;
    _stream = null;
    if (stream != null) return stream;
    return bytes!.isEmpty ? const Stream.empty() : Stream.value(bytes);
  }

  /// The bytes of this body, handed out whole when they are known in
  /// advance, or null for a stream or a body already read, which this call
  /// leaves as it was.
  ///
  /// A server that writes a whole body in one call, as the engine does,
  /// takes it this way and falls back on [read] for a stream.
  ///
  /// ```dart
  /// _Body('hi').takeBytes(); // [104, 105]
  /// _Body(Stream.value([1])).takeBytes(); // null
  /// ```
  List<int>? takeBytes() {
    final bytes = _bytes;
    if (_taken || bytes == null) return null;
    _taken = true;
    _bytes = null;
    return bytes;
  }

  /// Whether [bytes], the UTF-8 encoding of [text], is plain ASCII: as many
  /// bytes as code units.
  ///
  /// UTF-8 writes a code unit under 0x80 in one byte and any other in two
  /// or three, a lone surrogate included, so the two counts are equal only
  /// when every code unit is ASCII; reading each byte again cost a quarter
  /// of the encoding of a text body.
  static bool _isPlainAscii(List<int> bytes, String text) =>
      bytes.length == text.length;
}
