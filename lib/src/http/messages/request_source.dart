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

/// What a [Request] reads of the message a client sent: its method, the
/// URL it asked for, its headers, its body and the connection it came on.
///
/// The request a route reads is the same whatever received it, so where
/// the message lives is this class's business alone: a request built in
/// memory, by a test or by [Request.copyWith], holds it here
/// ([_MemorySource]), and one the server received reads it from what the
/// server handed over ([_ShelfSource], from shelf_io). A source written
/// for another server gives the same members from its own head and body:
/// the headers by a name whose case does not matter, each with all its
/// values, the cookies a client sent over HTTP/2 in several fields joined
/// by `; ` into one, as a single field would carry them; the body as a
/// stream read once, with its declared length; and the address of the
/// peer.
///
/// [Request] keeps what routing adds on top, the parameters, the part of
/// the path the mounts took, the bound and the deadline of the body, so a
/// source never changes once built, save for its body being read.
///
/// ```dart
/// final source = _MemorySource('GET', Uri.parse('http://localhost/a'));
/// source.handlerPath; // /
/// source.carriesBody; // false
/// ```
sealed class _RequestSource {
  /// A source, for the subclasses.
  const _RequestSource();

  /// The method the client sent, as it arrived, such as `GET`.
  String get method;

  /// The whole URL the client asked for, scheme and host included.
  Uri get requestedUri;

  /// The part of [requestedUri]'s path that whatever handed the request
  /// over already took, `/` when it took none: shelf code that changed its
  /// path before it handed the request to scribe.
  String get handlerPath;

  /// The version of HTTP the request came with, such as `1.1`.
  String get protocolVersion;

  /// The headers, by a name whose case does not matter, the values of a
  /// repeated one joined by commas.
  Map<String, String> get headers;

  /// The headers, by a name whose case does not matter, each with all its
  /// values.
  Map<String, List<String>> get headersAll;

  /// The length the request declares for its body, or null when it
  /// declares none, as a chunked body does.
  int? get contentLength;

  /// Whether the request carries a body: a declared length over zero, or
  /// a chunked body, whose length is only known once it is read.
  bool get carriesBody;

  /// Whether the body was handed out already, by [read] or by the code
  /// the request came from.
  bool get bodyTaken;

  /// The body, as its bytes arrive.
  ///
  /// Throws a [StateError] when it was handed out already.
  Stream<List<int>> read();

  /// The text of the body that code which held the request before scribe
  /// read and kept, or null.
  Completer<String>? get keptText;

  /// The connection the request arrived on, or null for a request no
  /// server received.
  HttpConnectionInfo? get connectionInfo;

  /// This source with [headers] added or replaced, a header set to null
  /// removed, and the body replaced by [body] unless it is null, in which
  /// case the copy shares this body.
  _RequestSource changed({Map<String, Object?>? headers, Object? body});
}

/// A request held in memory: the source of a [Request] built by a
/// constructor, by a test or by [Request.copyWith].
///
/// It checks what shelf checked of a request it built: a method that is
/// not empty, an absolute URL without a fragment and whose path and query
/// parse, so a test that builds a request it could not have received
/// learns it at once.
final class _MemorySource extends _RequestSource {
  /// The request sent with [method] to [requestedUri], with [headers] and
  /// [body], a text encoded with [encoding], bytes or a stream.
  ///
  /// Throws an [ArgumentError] when [method] is empty or [requestedUri] is
  /// not an absolute URL without a fragment.
  factory _MemorySource(
    String method,
    Uri requestedUri, {
    Map<String, Object>? headers,
    Object? body,
    Encoding? encoding,
  }) {
    final message = _Body(body, encoding);
    return _MemorySource._(
      _checkedMethod(method),
      _checkedUri(requestedUri),
      _framed(_expandedHeaders(headers), message),
      message,
    );
  }

  /// The request of the given parts, already checked.
  _MemorySource._(this.method, this.requestedUri, this._headers, this._body);

  @override
  final String method;

  @override
  final Uri requestedUri;

  /// The headers of this request, its length among them when its body
  /// knows it.
  final _Headers _headers;

  /// The body of this request.
  final _Body _body;

  @override
  String get handlerPath => '/';

  @override
  String get protocolVersion => '1.1';

  @override
  Map<String, String> get headers => _headers.single;

  @override
  Map<String, List<String>> get headersAll => _headers;

  @override
  int? get contentLength {
    final length = _headers.single['content-length'];
    return length == null ? null : int.parse(length);
  }

  @override
  bool get carriesBody {
    final length = contentLength;
    return (length != null && length > 0) ||
        _headers.containsKey('transfer-encoding');
  }

  @override
  bool get bodyTaken => _body._taken;

  @override
  Stream<List<int>> read() => _body.read();

  @override
  Completer<String>? get keptText => null;

  @override
  HttpConnectionInfo? get connectionInfo => null;

  @override
  _MemorySource changed({Map<String, Object?>? headers, Object? body}) {
    final message = body == null ? _body : _Body(body);
    return _MemorySource._(
      method,
      requestedUri,
      _framed(_changedHeaders(_headers, headers), message),
      message,
    );
  }

  /// [method], which must not be empty.
  static String _checkedMethod(String method) {
    if (method.isEmpty) {
      throw ArgumentError.value(method, 'method', 'cannot be empty.');
    }
    return method;
  }

  /// [uri], which must be absolute, without a fragment, and parse.
  static Uri _checkedUri(Uri uri) {
    try {
      uri
        ..pathSegments
        ..queryParametersAll;
    } on FormatException catch (error) {
      throw ArgumentError.value(
        uri,
        'requestedUri',
        'URI parsing failed: $error',
      );
    }
    if (!uri.isAbsolute) {
      throw ArgumentError.value(
        uri,
        'requestedUri',
        'must be an absolute URL.',
      );
    }
    if (uri.fragment.isNotEmpty) {
      throw ArgumentError.value(
        uri,
        'requestedUri',
        'may not have a fragment.',
      );
    }
    return uri;
  }
}
