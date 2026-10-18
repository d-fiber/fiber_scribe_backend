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

/// An HTTP response, as a route returns it.
///
/// A route builds one with the constructor that matches its body: text
/// with the default constructor, JSON with [Response.json], bytes with
/// [Response.bytes], a stream with [Response.stream], a redirect with
/// [Response.movedPermanently]. Middleware reads it back with [body] or
/// [json], which can be called more than once, and changes it with
/// [copyWith]. A test mocking a route's collaborators may also implement
/// it, which is why it stays open.
///
/// ```dart
/// Response onRequest(RequestContext context) {
///   return Response.json(statusCode: 201, body: {'id': 42});
/// }
/// ```
class Response with _MessageBody implements Result<Never> {
  /// A response with a text [body], encoded with [encoding], UTF-8 by
  /// default.
  ///
  /// A null [body] sends none. The content type defaults to
  /// `text/plain; charset=utf-8` when [body] is set and [headers] name
  /// none.
  Response({
    int statusCode = 200,
    String? body,
    Map<String, Object>? headers,
    Encoding? encoding,
  }) : this._(
         shelf.Response(
           statusCode,
           body: body,
           headers: headers,
           encoding: encoding,
         ),
       );

  /// A response whose [body] is sent as its chunks arrive.
  ///
  /// The server buffers what it writes unless [bufferOutput] is false, in
  /// which case each chunk goes out at once: what a server-sent event or a
  /// progress stream needs, and what costs a system call per chunk when
  /// the chunks are small.
  Response.stream({
    int statusCode = 200,
    Stream<List<int>>? body,
    Map<String, Object>? headers,
    bool bufferOutput = true,
  }) : this._(
         shelf.Response(
           statusCode,
           body: body,
           headers: headers,
           context: bufferOutput
               ? null
               : {Response.shelfBufferOutputContextKey: false},
         ),
       );

  /// A response with the bytes of [body].
  Response.bytes({
    int statusCode = 200,
    List<int>? body,
    Map<String, Object>? headers,
  }) : this._(shelf.Response(statusCode, body: body, headers: headers));

  /// A response with [body] encoded as JSON, an empty object by default.
  ///
  /// The content type is `application/json; charset=utf-8` unless
  /// [headers] set one, whatever the case of its name. A null [body] sends
  /// no body at all.
  ///
  /// ```dart
  /// Response.json(body: [1, 2]); // [1,2]
  /// ```
  Response.json({
    int statusCode = 200,
    Object? body = const <String, Object?>{},
    Map<String, Object> headers = const <String, Object>{},
  }) : this._(_jsonResponse(statusCode, body, headers));

  /// A 301 response that sends the client to [location], set as the
  /// `Location` header.
  Response.movedPermanently({
    required String location,
    String? body,
    Map<String, Object> headers = const <String, Object>{},
    Encoding? encoding,
  }) : this(
         statusCode: HttpStatus.movedPermanently,
         headers: {...headers, HttpHeaders.locationHeader: location},
         body: body,
         encoding: encoding,
       );

  /// A response around the shelf [_response].
  Response._(this._response);

  /// The shelf response of [Response.json], encoded to UTF-8 bytes in one
  /// pass by [_jsonUtf8].
  ///
  /// `jsonEncode` builds a string that shelf then encodes to bytes, a
  /// second pass over every reply; writing the bytes directly gives the
  /// same bytes in about 40 % less time for a page of a hundred items. The
  /// string path stays only when [headers] set their own content type, so
  /// that shelf still adds its charset there.
  static shelf.Response _jsonResponse(
    int statusCode,
    Object? body,
    Map<String, Object> headers,
  ) {
    if (_namesContentType(headers)) {
      return shelf.Response(
        statusCode,
        body: body == null ? null : jsonEncode(body),
        headers: headers,
      );
    }
    return shelf.Response(
      statusCode,
      body: body == null ? null : _jsonUtf8.convert(body),
      headers: {
        HttpHeaders.contentTypeHeader: ContentType.json.value,
        ...headers,
      },
    );
  }

  /// The encoder of JSON straight to UTF-8 bytes, shared by every reply.
  static final _jsonUtf8 = JsonUtf8Encoder();

  /// This response itself: a route that builds its own response returns
  /// it as its result.
  @override
  Response toResponse() => this;

  /// The key of the shelf response context that shelf_io reads to decide
  /// whether to buffer what it writes.
  @visibleForTesting
  static const shelfBufferOutputContextKey = 'shelf.io.buffer_output';

  /// The key of the shelf context that holds the body once [body] read it.
  static const _responseBodyKey = 'scribe.response.body';

  /// The shelf response this one wraps.
  ///
  /// [body] replaces it with a copy that remembers the text it read, which
  /// is why it is not final.
  shelf.Response _response;

  @override
  Stream<List<int>> _readBody() => _response.read();

  @override
  Future<String> _readBodyText() => _response.readAsString();

  /// The text an earlier [body] kept in the context of the wrapped
  /// response, which a copy made by [copyWith] keeps too.
  @override
  Completer<String>? get _kept =>
      _response.context[_responseBodyKey] as Completer<String>?;

  @override
  void _keepBody(Completer<String> body) {
    _response = _response.change(context: {_responseBodyKey: body});
  }

  /// Whether this response is [Router.routeNotFound] or a copy of it, which
  /// an enclosing router answers by trying its next route.
  bool get _isRouteNotFound => _response.context[_routeNotFoundKey] == true;

  /// The status code of this response.
  int get statusCode => _response.statusCode;

  /// The headers of this response, with case-insensitive names.
  ///
  /// The map cannot be modified; [copyWith] makes a response with other
  /// headers.
  @override
  Map<String, String> get headers => _response.headers;

  /// What middleware attached to this response for the server, such as
  /// [shelfBufferOutputContextKey]. It cannot be modified.
  @visibleForTesting
  Map<String, Object> get context => _response.context;

  /// A copy of this response with [headers] added or replaced, or another
  /// [body]. A header set to null is removed.
  ///
  /// A copy with another [body] forgets the text [body] kept, so a
  /// middleware that reads the body and rewrites it hands the new text to
  /// whoever reads it next.
  Response copyWith({Map<String, Object?>? headers, Object? body}) {
    return Response._(
      _response.change(
        headers: headers,
        body: body,
        context: body == null ? null : {_responseBodyKey: null},
      ),
    );
  }

  /// Whether [headers] set a content type, whatever the case of its name.
  static bool _namesContentType(Map<String, Object> headers) {
    return headers.keys.any(
      (name) => name.toLowerCase() == HttpHeaders.contentTypeHeader,
    );
  }
}

/// A response that one instance answers many requests with, such as
/// [Router.routeNotFound].
///
/// A shelf body is a stream that can be read once, so a response kept in a
/// static field gives each reader a fresh body built from [_text]
/// instead of the stream the first reader drained.
final class _FixedResponse extends Response {
  /// A response with [statusCode] and the text [message] as its body, and
  /// [context] for the server and the routers.
  _FixedResponse(
    int statusCode,
    String message, {
    Map<String, Object>? context,
  }) : _text = message,
       _textBytes = utf8.encode(message),
       super._(shelf.Response(statusCode, body: message, context: context));

  /// The text this response always carries.
  final String _text;

  /// [_text] encoded once, in UTF-8.
  final List<int> _textBytes;

  /// The wrapped response with a body no one has read yet.
  ///
  /// Each read builds a shelf response, so the members that do not touch
  /// the body, [statusCode], [headers], [context] and [_isRouteNotFound],
  /// read the one built once instead: a router asks [_isRouteNotFound] of
  /// every mount that found nothing, and a [Cascade] the [statusCode] of
  /// every response that falls through.
  @override
  shelf.Response get _response => super._response.change(body: _textBytes);

  @override
  int get statusCode => super._response.statusCode;

  @override
  Map<String, String> get headers => super._response.headers;

  @override
  Map<String, Object> get context => super._response.context;

  @override
  bool get _isRouteNotFound =>
      super._response.context[_routeNotFoundKey] == true;

  @override
  Stream<List<int>> bytes() => Stream.value(_textBytes);

  @override
  Future<String> body() async => _text;

  /// A copy of this response, which keeps [_text] as its body unless
  /// [body] gives another.
  @override
  Response copyWith({Map<String, Object?>? headers, Object? body}) {
    return super.copyWith(headers: headers, body: body ?? _text);
  }
}

/// A response of [statusCode] with the text [message], which one instance
/// answers every request with, its body built anew for each reader.
///
/// A handler that answers most requests the same way, such as the static
/// files answering 404 to every path that is a route, keeps one rather
/// than building a shelf response, its body encoded, for each request.
///
/// ```dart
/// final notFound = sharedResponse(HttpStatus.notFound, 'Not Found');
/// ```
@internal
Response sharedResponse(int statusCode, String message) =>
    _FixedResponse(statusCode, message);

/// [response] as the answer to a `HEAD`: its headers, the length GET
/// would send among them, and no body.
///
/// RFC 9110 lets a `HEAD` announce a `Content-Length` only when it is the
/// one GET would send. A response that declares one keeps it, which shelf
/// takes as an explicit length for the empty body; one that declares none,
/// a stream, is marked chunked so that shelf adds no length of zero, and
/// dart:io sends no body for a `HEAD` and never reads the stream.
Response _headOf(Response response) => response.copyWith(
  headers: response.headers.containsKey(HttpHeaders.contentLengthHeader)
      ? const <String, Object?>{}
      : {HttpHeaders.transferEncodingHeader: 'chunked'},
  body: <int>[],
);
