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
/// scribe holds the status, the headers, each with all its values, and the
/// body itself, bytes known in advance or a stream; the server it is sent
/// through writes them as they are, announcing the length of a body whose
/// bytes are known.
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
  }) : this._(statusCode, _Body(body, encoding), _expandedHeaders(headers));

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
         statusCode,
         _Body(body),
         _expandedHeaders(headers),
         bufferOutput: bufferOutput,
       );

  /// A response with the bytes of [body].
  Response.bytes({
    int statusCode = 200,
    List<int>? body,
    Map<String, Object>? headers,
  }) : this._(statusCode, _Body(body), _expandedHeaders(headers));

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
  }) : this._(statusCode, _jsonBody(body, headers), _jsonHeaders(headers));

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

  /// A response of [statusCode] with [body] and [headers], completed with
  /// what the body tells of itself ([_framed]), written at once unless
  /// [_bufferOutput] is false.
  ///
  /// [_routeNotFound] marks [Router.routeNotFound] and its copies, and
  /// [_shelfContext] holds what a response built by shelf code carried for
  /// shelf_io, handed back to it as it was. Throws an [ArgumentError] for a
  /// status under 100.
  Response._(
    this.statusCode,
    _Body body,
    Map<String, List<String>>? headers, {
    bool bufferOutput = true,
    bool routeNotFound = false,
    Map<String, Object> shelfContext = const {},
  }) : _body = body,
       _headers = _framed(headers, body),
       _bufferOutput = bufferOutput,
       _routeNotFound = routeNotFound,
       _shelfContext = shelfContext {
    if (statusCode < 100) {
      throw ArgumentError('Invalid status code: $statusCode.');
    }
  }

  /// The body of [Response.json], [body] encoded to UTF-8 bytes in one
  /// pass by [_jsonUtf8].
  ///
  /// `jsonEncode` builds a string that is then encoded to bytes, a second
  /// pass over every reply; writing the bytes directly gives the same
  /// bytes in about 40 % less time for a page of a hundred items. The
  /// string path stays only when [headers] set their own content type, so
  /// that its charset is still added there.
  static _Body _jsonBody(Object? body, Map<String, Object> headers) {
    if (body == null) return _Body(null);
    if (_namesContentType(headers)) return _Body(jsonEncode(body));
    return _Body(_jsonUtf8.convert(body));
  }

  /// The headers of [Response.json]: [headers], with the content type of
  /// JSON first unless they set their own.
  static Map<String, List<String>>? _jsonHeaders(Map<String, Object> headers) {
    if (_namesContentType(headers)) return _expandedHeaders(headers);
    return _expandedHeaders({
      HttpHeaders.contentTypeHeader: ContentType.json.value,
      ...headers,
    });
  }

  /// The encoder of JSON straight to UTF-8 bytes, shared by every reply.
  static final _jsonUtf8 = JsonUtf8Encoder();

  /// This response itself: a route that builds its own response returns
  /// it as its result.
  @override
  Response toResponse() => this;

  /// The key of the shelf response context that shelf_io reads to decide
  /// whether to buffer what it writes, set in [context] when
  /// [Response.stream] was told not to buffer.
  @visibleForTesting
  static const shelfBufferOutputContextKey = 'shelf.io.buffer_output';

  /// The body of this response, read once.
  final _Body _body;

  /// The headers of this response, its length among them when its body
  /// knows it.
  final _Headers _headers;

  /// Whether the server may buffer what it writes of the body, false for a
  /// stream whose chunks must go out as they come.
  final bool _bufferOutput;

  /// Whether this response is [Router.routeNotFound] or a copy of it, which
  /// an enclosing router answers by trying its next route.
  final bool _routeNotFound;

  /// What a response built by shelf code carried in its context for
  /// shelf_io, handed back to shelf as it was; empty for a response scribe
  /// built.
  final Map<String, Object> _shelfContext;

  /// The text [body] read and keeps, null before the first read; a copy
  /// with the same body keeps it too.
  Completer<String>? _keptText;

  @override
  Stream<List<int>> _readBody() => _body.read();

  @override
  Future<String> _readBodyText() =>
      (_charsetOf(headers) ?? utf8).decodeStream(_body.read());

  @override
  Completer<String>? get _kept => _keptText;

  @override
  void _keepBody(Completer<String> body) => _keptText = body;

  /// Whether this response is [Router.routeNotFound] or a copy of it, which
  /// an enclosing router answers by trying its next route.
  bool get _isRouteNotFound => _routeNotFound;

  /// The status code of this response.
  final int statusCode;

  /// The headers of this response, with case-insensitive names, and values
  /// of a repeated header joined by commas.
  ///
  /// The map cannot be modified; [copyWith] makes a response with other
  /// headers.
  @override
  Map<String, String> get headers => _headers.single;

  /// What this response asks of a shelf server: [shelfBufferOutputContextKey]
  /// set to false for a stream that must not be buffered, and what shelf
  /// code that built it attached. It cannot be modified.
  @visibleForTesting
  Map<String, Object> get context => UnmodifiableMapView({
    ..._shelfContext,
    if (!_bufferOutput) shelfBufferOutputContextKey: false,
  });

  /// A copy of this response with [headers] added or replaced, or another
  /// [body]. A header set to null is removed, whatever the case of its
  /// name.
  ///
  /// A copy with another [body] forgets the text [body] kept, so a
  /// middleware that reads the body and rewrites it hands the new text to
  /// whoever reads it next. A copy with the same body shares it, so it can
  /// be read once between the two, and keeps the text it kept.
  Response copyWith({Map<String, Object?>? headers, Object? body}) {
    final copy = Response._(
      statusCode,
      body == null ? _body : _Body(body),
      _changedHeaders(_headers, headers),
      bufferOutput: _bufferOutput,
      routeNotFound: _routeNotFound,
      shelfContext: _shelfContext,
    );
    if (body == null) copy._keptText = _keptText;
    return copy;
  }

  /// A copy of this response without its body, and with every header it
  /// has, `Content-Length` included when it set one.
  Response _withoutBody() => Response._(
    statusCode,
    _Body.unannounced(),
    _headers,
    bufferOutput: _bufferOutput,
    routeNotFound: _routeNotFound,
    shelfContext: _shelfContext,
  );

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
/// A body can be read once, so a response kept in a static field gives
/// each reader a fresh body built from [_textBytes] instead of the one the
/// first reader drained; its status and headers are the ones built once.
final class _FixedResponse extends Response {
  /// A response with [statusCode] and the text [message] as its body, of
  /// [contentType] when given, marked as [Router.routeNotFound] when
  /// [routeNotFound] is true.
  _FixedResponse(
    int statusCode,
    String message, {
    String? contentType,
    super.routeNotFound,
  }) : _text = message,
       _textBytes = utf8.encode(message),
       super._(
         statusCode,
         _Body(message),
         contentType == null
             ? null
             : {
                 HttpHeaders.contentTypeHeader: [contentType],
               },
       );

  /// The refusal of [statusCode] in the JSON the engine answers its own
  /// refusals with, `{"error":{"kind":"<kind>","message":"<message>"}}`,
  /// marked as [Router.routeNotFound] when [routeNotFound] is true.
  ///
  /// A path no route serves gets the 404 of the engine when the engine
  /// routes it, and this one when a handler of scribe answers it, so the
  /// client, and the SDK that reads `kind`, see one answer whoever wrote
  /// it.
  _FixedResponse.refusal(
    int statusCode,
    String kind,
    String message, {
    bool routeNotFound = false,
  }) : this(
         statusCode,
         jsonEncode({
           'error': {'kind': kind, 'message': message},
         }),
         contentType: ContentType.json.value,
         routeNotFound: routeNotFound,
       );

  /// The text this response always carries.
  final String _text;

  /// [_text] encoded once, in UTF-8.
  final List<int> _textBytes;

  /// A body no one has read yet, for each reader.
  @override
  _Body get _body => _Body(_textBytes);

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

/// The 404 of a path nothing serves, in the JSON of the engine's own 404,
/// `{"error":{"kind":"missing","message":"Route not found."}}`, one
/// instance for every such request.
///
/// The probes of `/_health`, the scrape of `/_metrics` and the reserve of
/// `/_alchemy` answer it for a path below them that they do not serve, as
/// the engine answers a path no route of its table serves.
///
/// ```dart
/// if (path != livePath) return missingAnswer;
/// ```
@internal
final Response missingAnswer = _FixedResponse.refusal(
  HttpStatus.notFound,
  'missing',
  'Route not found.',
);

/// The 405 of a method a path does not answer, in the JSON of the
/// engine's own 405, one instance for every such request.
@internal
final Response methodNotAllowedAnswer = _FixedResponse.refusal(
  HttpStatus.methodNotAllowed,
  'methodNotAllowed',
  'This route does not answer this method.',
);

/// [response] as the answer to a `HEAD`: its headers, the length GET
/// would send among them, and no body.
///
/// RFC 9110 lets a `HEAD` announce a `Content-Length` only when it is the
/// one GET would send. A response that declares one keeps it; one that
/// declares none, a stream, gets none, and no `Transfer-Encoding` either:
/// framing is the business of the server that writes the response, which
/// sends no body for a `HEAD` whatever the headers say.
Response _headOf(Response response) => response._withoutBody();
