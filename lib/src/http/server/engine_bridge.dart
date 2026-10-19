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

/// A request the engine received: what [Request] reads, taken from the
/// head and the body of an [engine.EngineRequest].
///
/// The engine has read the request line and the headers, routed the
/// request and checked its bounds, so this source only reshapes what it
/// handed over: the headers by a name whose case does not matter, the
/// cookies a client sent over HTTP/2 in several fields joined by `; ` into
/// one (RFC 9113, section 8.2.3), as a single field of HTTP/1.1 carries
/// them, the address the client asked for rebuilt from the scheme, the
/// host and the path the engine read, and the peer of the connection.
/// The body is read once, through [engine.EngineRequest.body], and a body
/// the engine refuses to deliver, too large, too slow or cut, fails its
/// read with the [Refusal] scribe gives the same failure.
///
/// ```dart
/// final request = Request._(_EngineSource(exchange));
/// request.headers['cookie']; // a=1; b=2, whatever the version of HTTP
/// ```
final class _EngineSource extends _RequestSource {
  /// The source of [exchange], its headers read once from its head.
  _EngineSource(this.exchange)
    : _headers = _headersOf(exchange.head.headers),
      _shared = _EngineBody(exchange),
      _replaced = null;

  /// A copy of a source of [exchange] with [_headers] and [_replaced].
  _EngineSource._(this.exchange, this._headers, this._shared, this._replaced);

  /// The request the engine handed over.
  final engine.EngineRequest exchange;

  /// The headers of this request, the changes of a copy included.
  final _Headers _headers;

  /// The body of [exchange], shared by every copy that keeps it, so that it
  /// is read once between them.
  final _EngineBody _shared;

  /// The body a copy was given in place of the body of [exchange], or null
  /// when it keeps that body.
  final _Body? _replaced;

  /// The address the client asked for, built once.
  late final Uri _requestedUri = _uriOf(exchange.head);

  /// The connection of this request, read from the peer once.
  late final _EngineConnection _connection = _EngineConnection.of(
    exchange.head.peer,
  );

  @override
  String get method => exchange.head.method;

  @override
  Uri get requestedUri => _requestedUri;

  @override
  String get handlerPath => '/';

  /// The version of HTTP the request came with, `1.0`, `1.1` or `2`.
  @override
  String get protocolVersion {
    final version = exchange.head.version;
    return version.startsWith('HTTP/') ? version.substring(5) : version;
  }

  @override
  Map<String, String> get headers => _headers.single;

  @override
  Map<String, List<String>> get headersAll => _headers;

  @override
  int? get contentLength {
    if (_replaced case final body?) return body.contentLength;
    final length = _headers.single['content-length'];
    return length == null ? null : int.tryParse(length);
  }

  /// Whether the request carries a body: one the engine streams, a
  /// declared length over zero, a chunked body, or any body of HTTP/2
  /// that declares no length.
  ///
  /// HTTP/2 carries a body in frames without `Content-Length`, and the
  /// engine hands a small one over with the request without saying so in
  /// the head: such a request is taken to carry one, and reading it gives
  /// what came, nothing when nothing did.
  @override
  bool get carriesBody {
    if (_replaced case final body?) return (body.contentLength ?? 1) > 0;
    final head = exchange.head;
    final length = contentLength;
    return head.bodyStreams ||
        (length != null && length > 0) ||
        _headers.containsKey('transfer-encoding') ||
        (length == null && head.version == 'HTTP/2');
  }

  @override
  bool get bodyTaken => _replaced?._taken ?? _shared.taken;

  @override
  Stream<List<int>> read() => _replaced?.read() ?? _shared.read();

  @override
  Completer<String>? get keptText => null;

  @override
  HttpConnectionInfo get connectionInfo => _connection;

  @override
  _EngineSource changed({Map<String, Object?>? headers, Object? body}) {
    final replaced = body == null ? _replaced : _Body(body);
    final changed = _changedHeaders(_headers, headers);
    return _EngineSource._(
      exchange,
      replaced == null ? _Headers.of(changed) : _framed(changed, replaced),
      _shared,
      replaced,
    );
  }

  /// The headers of [fields], in the order the engine read them, each name
  /// with all its values, the `cookie` fields joined by `; ` into one.
  static _Headers _headersOf(List<(String, String)> fields) {
    final grouped = <String, List<String>>{};
    for (final (name, value) in fields) {
      (grouped[name] ??= []).add(value);
    }
    final cookies = grouped['cookie'];
    if (cookies != null && cookies.length > 1) {
      grouped['cookie'] = [cookies.join('; ')];
    }
    return _Headers._(grouped.entries);
  }

  /// The address [head] asked for: its scheme, the host the engine read,
  /// `localhost` when the request named none, and its path and query as
  /// the client sent them, percent-encoded.
  static Uri _uriOf(engine.RequestHead head) {
    final scheme = head.https ? 'https' : 'http';
    final host = head.host ?? 'localhost';
    final query = head.query;
    return Uri.parse(
      '$scheme://$host${head.path}${query == null ? '' : '?$query'}',
    );
  }
}

/// The body of an [engine.EngineRequest], read once whatever copy of its
/// source asks.
final class _EngineBody {
  /// The body of [_exchange], not read yet.
  _EngineBody(this._exchange);

  /// The request whose body this is.
  final engine.EngineRequest _exchange;

  /// Whether [read] handed this body out.
  bool taken = false;

  /// The body, as its bytes arrive, a failure of the engine to deliver it
  /// turned into the [Refusal] scribe answers it with: 413 for a body over
  /// the bound of the route, 400 for one that did not arrive in time or
  /// whole.
  ///
  /// Throws a [StateError] when it was handed out already.
  Stream<List<int>> read() {
    if (taken) {
      throw StateError(
        "The 'read' method can only be called once on a request or a "
        'response.',
      );
    }
    taken = true;
    return _exchange.body().transform(
      StreamTransformer<Uint8List, List<int>>.fromHandlers(
        handleError: (error, stackTrace, sink) =>
            sink.addError(_refusalOf(error), stackTrace),
      ),
    );
  }

  /// The [Refusal] of [error], the failure the engine reported for a
  /// body, or [error] itself when it is another.
  static Object _refusalOf(Object error) => switch (error) {
    engine.EngineBodyError(reason: engine.BodyErrorReason.tooLarge) =>
      const Refusal.tooLarge('The body is larger than this route accepts.'),
    engine.EngineBodyError(reason: engine.BodyErrorReason.timedOut) => _late(),
    engine.EngineBodyError() || engine.EngineClosedError() =>
      const Refusal.invalid('The body did not arrive whole.'),
    _ => error,
  };
}

/// The connection a request reached the engine on, as
/// [Request.connectionInfo] gives it: the address and the port of the
/// peer.
///
/// The engine does not say which port it listens on per request, so
/// [localPort] is zero.
final class _EngineConnection implements HttpConnectionInfo {
  /// The connection of the peer at [remoteAddress] and [remotePort].
  _EngineConnection(this.remoteAddress, this.remotePort);

  /// The connection of [peer], written `127.0.0.1:5000` or `[::1]:5000`
  /// as the engine writes a socket address, or the unspecified address on
  /// port zero when it does not parse.
  factory _EngineConnection.of(String peer) {
    final colon = peer.lastIndexOf(':');
    final host = colon < 0 ? peer : peer.substring(0, colon);
    final port = colon < 0 ? null : int.tryParse(peer.substring(colon + 1));
    final bare = host.startsWith('[') && host.endsWith(']')
        ? host.substring(1, host.length - 1)
        : host;
    return _EngineConnection(
      InternetAddress.tryParse(bare) ?? InternetAddress.anyIPv4,
      port ?? 0,
    );
  }

  @override
  final InternetAddress remoteAddress;

  @override
  final int remotePort;

  @override
  int get localPort => 0;
}

/// The identifier and the client address the engine gave [request], or
/// null for a request the engine did not receive.
///
/// The engine writes its own identifier in `x-request-id` on every answer
/// of a route, and reads the client address behind `TRUSTED_PROXY_HOPS`
/// as `requestScope()` does, so `requestScope()` takes both from it: the
/// log of a request then carries the identifier its client reads.
///
/// ```dart
/// final identity = engineIdentityOf(context.request);
/// identity?.requestId; // 0199...
/// ```
@internal
({String requestId, String clientIp})? engineIdentityOf(Request request) {
  if (request._source case _EngineSource(:final exchange)) {
    return (
      requestId: exchange.head.requestId,
      clientIp: exchange.head.clientIp,
    );
  }
  return null;
}

/// The request the engine handed over for [request], or null for a request
/// shelf_io or code in memory built.
///
/// The WebSocket upgrade of scribe accepts a socket through it on the
/// engine, where no connection is there to hijack.
///
/// ```dart
/// final socket = engineRequestOf(context.request)?.acceptWebSocket();
/// ```
@internal
engine.EngineRequest? engineRequestOf(Request request) =>
    switch (request._source) {
      _EngineSource(:final exchange) => exchange,
      _ => null,
    };

/// Writes [response] as the answer to [exchange], and completes once its
/// body is written or the client is gone.
///
/// The engine frames every answer itself and refuses a framing header the
/// host sets, so the length scribe computed is left out, except on the
/// answer to a `HEAD`, which carries no body for the engine to measure and
/// keeps the length the `GET` would have sent. A response that names no
/// type is sent as `text/plain; charset=utf-8`, the type dart:io gives
/// every response under shelf_io, so a route answers the same on both
/// servers. A body whose bytes are
/// known goes in one call; a stream goes through an
/// [engine.EngineBodySink], each chunk waiting for room in the engine,
/// and is aborted when it fails, so the client sees the answer cut rather
/// than complete. A header the engine would refuse, a status outside 200
/// to 599, or a body read before by code that kept no text of it, answer
/// 500 with the reason in the log, as [serve] does.
Future<void> _answerOnEngine(
  engine.EngineRequest exchange,
  Response response,
) async {
  final refused = _unsendableHeader(response._headers);
  if (refused != null) {
    _logUnsendable(refused);
    return _answerOnEngine(exchange, _internalError());
  }
  final status = response.statusCode;
  if (status < 200 || status > 599) {
    _serveLog.error(
      'a status the engine cannot send, answered 500 instead',
      fields: {'status': status},
    );
    return _answerOnEngine(exchange, _internalError());
  }
  final head = exchange.head.method == 'HEAD';
  final headers = [
    for (final MapEntry(key: name, value: values) in response._headers.entries)
      if (head || name.toLowerCase() != 'content-length')
        for (final value in values) (name, value),
    if (!response._headers.containsKey('content-type')) _plainText,
  ];
  final body = response._body;
  if (body.takeBytes() case final bytes?) {
    exchange.respond(status, headers: headers, body: bytes);
    return;
  }
  if (body._taken) {
    final kept = response._keptText;
    if (kept == null) {
      _serveLog.error('a response body was read before it was sent');
      return _answerOnEngine(exchange, _internalError());
    }
    exchange.respond(
      status,
      headers: headers,
      body: (_charsetOf(response.headers) ?? utf8).encode(await kept.future),
    );
    return;
  }
  await _streamOnEngine(exchange, status, headers, body.read());
}

/// The type dart:io gives a response that names none, which the engine
/// path gives it too.
const _plainText = ('content-type', 'text/plain; charset=utf-8');

/// Answers [exchange] with [status], [headers] and the body of [stream],
/// written chunk by chunk as the engine makes room.
///
/// A client gone stops the stream, which closes what it reads, such as a
/// file; a stream that fails aborts the answer, and the failure goes to
/// the log as an escaped error.
Future<void> _streamOnEngine(
  engine.EngineRequest exchange,
  int status,
  List<(String, String)> headers,
  Stream<List<int>> stream,
) async {
  final sink = exchange.respondStream(status, headers: headers);
  if (sink == null) {
    await stream.listen(null).cancel();
    return;
  }
  try {
    await for (final chunk in stream) {
      await sink.add(chunk);
    }
    await sink.close();
  } on engine.EngineClosedError {
    return;
  } on Object catch (error, stackTrace) {
    sink.abort();
    _escaped(error, stackTrace);
  }
}
