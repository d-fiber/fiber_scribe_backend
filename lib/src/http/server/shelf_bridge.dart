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

/// The scribe handler that calls the shelf [handler].
///
/// A project reuses a shelf handler, such as a proxy or a WebSocket
/// handler, as a route this way.
///
/// ```dart
/// Handler onRequest = fromShelfHandler(proxyHandler('https://example.com'));
/// ```
Handler fromShelfHandler(shelf.Handler handler) {
  return (context) async {
    return _responseOfShelf(
      await handler(_stashed(_shelfRequestOf(context.request), context._state)),
    );
  };
}

/// The scribe middleware that runs the shelf [middleware].
///
/// The values a scribe middleware provided above it reach the handler below
/// it, since both read the same shelf request.
///
/// ```dart
/// Handler middleware(Handler handler) {
///   return handler.use(fromShelfMiddleware(corsHeaders()));
/// }
/// ```
Middleware fromShelfMiddleware(shelf.Middleware middleware) {
  return (handler) {
    return (context) async {
      final inner = middleware(_toShelfHandler(handler));
      return _responseOfShelf(
        await inner(_stashed(_shelfRequestOf(context.request), context._state)),
      );
    };
  };
}

/// The shelf handler that calls the scribe [handler], what shelf_io and a
/// shelf cascade expect.
shelf.Handler _toShelfHandler(Handler handler) {
  return (request) async =>
      _shelfResponseOf(await handler(_contextOfShelf(request)));
}

/// The context of the shelf [request] that shelf_io or shelf code handed
/// over, with the state a scribe handler above stashed in it, if any.
RequestContext _contextOfShelf(shelf.Request request) {
  final state = _stateOf(request);
  return RequestContext._sharing(
    Request._(_ShelfSource(request), state.params),
    state,
  );
}

/// The key of the shelf context under which [_stashed] puts the state of
/// a context.
const _stateKey = 'scribe/state';

/// The key of the shelf context that holds the text of a request body once
/// scribe read it, for the shelf code that hands the request back to
/// scribe.
const _requestBodyKey = 'scribe.request.body';

/// The key of the shelf context that holds the text of a response body
/// once scribe read it, so that a response that goes through shelf code
/// keeps it.
const _responseBodyKey = 'scribe.response.body';

/// The key of the shelf context under which shelf_io puts the connection a
/// request arrived on.
const _connectionInfoKey = 'shelf.io.connection_info';

/// The state [request] carries in its shelf context, set by [_stashed],
/// or an empty state for a request that comes straight from the server.
_ContextState _stateOf(shelf.Request request) {
  final stashed = request.context[_stateKey];
  return stashed is _ContextState ? stashed : const _ContextState();
}

/// The shelf [request] carrying [state], for shelf code that hands it back
/// to scribe code, and the route parameters under the key
/// `package:shelf_router` uses, for shelf code that reads them.
shelf.Request _stashed(shelf.Request request, _ContextState state) {
  return request.change(
    context: {_stateKey: state, _routeParamsKey: state.params},
  );
}

/// [request] as shelf code reads it: moved to the handler path of the
/// mounts above it, so its `url` and `handlerPath` are the ones the mounts
/// left, and holding the text [Request.body] kept, so scribe code it hands
/// the request back to reads it.
///
/// A request shelf_io received keeps its shelf request, which knows its
/// connection and can be hijacked for a WebSocket; one built in memory or
/// received by the engine becomes a shelf request whose body is read only
/// when shelf code reads it, and which cannot be hijacked.
shelf.Request _shelfRequestOf(Request request) {
  final handlerPath = request._handlerPath;
  final kept = request._keptText;
  switch (request._source) {
    case _ShelfSource(request: final received):
      if (handlerPath == null && kept == null) return received;
      return received.change(
        path: handlerPath?.substring(received.handlerPath.length),
        context: kept == null ? null : {_requestBodyKey: kept},
      );
    case _MemorySource() || _EngineSource():
      final source = request._source;
      return shelf.Request(
        source.method,
        source.requestedUri,
        protocolVersion: source.protocolVersion,
        headers: source.headersAll,
        handlerPath: handlerPath ?? source.handlerPath,
        body: _readLater(source.read),
        context: {_requestBodyKey: ?kept},
      );
  }
}

/// The stream of [open], called only once the stream is listened to, so a
/// body handed to shelf code stays unread until shelf code reads it.
Stream<List<int>> _readLater(Stream<List<int>> Function() open) async* {
  yield* open();
}

/// The shelf [response] shelf code answered with, as scribe holds it: its
/// status, headers and body, whether it asks not to be buffered, whether
/// it is [Router.routeNotFound] gone through shelf code, the text scribe
/// read of it, and the rest of its context, handed back to shelf as it
/// was.
Response _responseOfShelf(shelf.Response response) {
  final context = response.context;
  return Response._(
    response.statusCode,
    _Body(_readLater(response.read)),
    response.headersAll,
    bufferOutput: context[Response.shelfBufferOutputContextKey] != false,
    routeNotFound: context[_routeNotFoundKey] == true,
    shelfContext: {
      for (final MapEntry(:key, :value) in context.entries)
        if (key != _routeNotFoundKey &&
            key != _responseBodyKey &&
            key != Response.shelfBufferOutputContextKey)
          key: value,
    },
  ).._keptText = context[_responseBodyKey] as Completer<String>?;
}

/// [response] as shelf_io and shelf code read it, its body handed over and
/// what scribe marks on it carried in its context, so that it comes back
/// the same through [_responseOfShelf].
shelf.Response _shelfResponseOf(Response response) {
  return shelf.Response(
    response.statusCode,
    body: response._body.read(),
    headers: response._headers,
    context: {
      ...response._shelfContext,
      if (!response._bufferOutput) Response.shelfBufferOutputContextKey: false,
      if (response._routeNotFound) _routeNotFoundKey: true,
      _responseBodyKey: ?response._keptText,
    },
  );
}

/// A request shelf_io or shelf code handed over: what [Request] reads,
/// taken from the shelf [request].
///
/// The shelf request goes along unchanged, so that shelf code a route hands
/// it to finds its connection, its context and the hijack of a WebSocket.
final class _ShelfSource extends _RequestSource {
  /// The source of the shelf [request].
  _ShelfSource(this.request);

  /// The shelf request this source reads.
  final shelf.Request request;

  /// The shelf requests whose body [read] handed out, so that
  /// [Request._discardUnread] knows it was read without asking shelf,
  /// which only tells by throwing a [StateError], about two microseconds.
  ///
  /// It is keyed by the shelf request rather than kept in a field, since
  /// `serve` builds a source of its own around the request a route already
  /// read; a read that went through shelf code, on another shelf request,
  /// is found by the [StateError].
  static final _taken = Expando<bool>('scribe.request.bodyTaken');

  @override
  String get method => request.method;

  @override
  Uri get requestedUri => request.requestedUri;

  @override
  String get handlerPath => request.handlerPath;

  @override
  String get protocolVersion => request.protocolVersion;

  @override
  Map<String, String> get headers => request.headers;

  @override
  Map<String, List<String>> get headersAll => request.headersAll;

  @override
  int? get contentLength => request.contentLength;

  /// Whether the request carries a body: a declared length over zero, or a
  /// chunked body.
  ///
  /// A chunked body shows as a `Transfer-Encoding` header on a request
  /// built by shelf code, and, since shelf_io drops that header, as the
  /// zone value `serve` sets for a request it hands over ([_chunkedKey]).
  @override
  bool get carriesBody {
    final length = request.contentLength;
    return (length != null && length > 0) ||
        request.headers.containsKey('transfer-encoding') ||
        Zone.current[_chunkedKey] == true;
  }

  @override
  bool get bodyTaken => _taken[request] ?? false;

  @override
  Stream<List<int>> read() {
    _taken[request] = true;
    return request.read();
  }

  @override
  Completer<String>? get keptText =>
      request.context[_requestBodyKey] as Completer<String>?;

  @override
  HttpConnectionInfo? get connectionInfo =>
      request.context[_connectionInfoKey] as HttpConnectionInfo?;

  @override
  _ShelfSource changed({Map<String, Object?>? headers, Object? body}) {
    return _ShelfSource(
      request.change(
        headers: headers,
        body: body,
        context: body == null ? null : {_requestBodyKey: null},
      ),
    );
  }
}
