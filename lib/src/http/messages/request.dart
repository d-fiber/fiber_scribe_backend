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

/// The error [Request.method] throws for a method outside [HttpMethod].
///
/// It stays inside the library: a router answers such a request with its
/// method-not-allowed handler, and a route that reads the method of one
/// fails the request with a 500.
final class _UnsupportedHttpMethod implements Exception {
  /// The error for a request sent with [method].
  const _UnsupportedHttpMethod(this.method);

  /// The method the client sent, as it arrived.
  final String method;

  @override
  String toString() =>
      '''
Unsupported HTTP method: $method.
The following methods are supported:
${HttpMethod.values.map((method) => method.value).join(', ')}.''';
}

/// An HTTP request, as a route reads it.
///
/// It reads the message a server received or a test built from its source
/// (`_RequestSource`), and adds what a route needs on top: the [method]
/// as an [HttpMethod], the path
/// parameters a router captured, and a body that can be read as text,
/// JSON or a form more than once. A route receives it through
/// [RequestContext.request]; a test builds one with a constructor and
/// passes it to a mocked context.
///
/// ```dart
/// final request = Request.post(
///   Uri.parse('http://localhost/items'),
///   body: '{"name": "pen"}',
/// );
/// await request.json(); // {name: pen}
/// ```
class Request with _MessageBody {
  /// A request sent with [method] to [uri].
  ///
  /// [body] is a [String], a list of bytes or a byte stream, encoded with
  /// [encoding] when it is a string, UTF-8 by default. [method] may be any
  /// string, but [Request.method] throws for one outside [HttpMethod].
  Request(
    String method,
    Uri uri, {
    Map<String, Object>? headers,
    Object? body,
    Encoding? encoding,
  }) : this._(
         _MemorySource(
           method,
           uri,
           headers: headers,
           body: body,
           encoding: encoding,
         ),
       );

  /// A DELETE request to [uri].
  Request.delete(
    Uri uri, {
    Map<String, Object>? headers,
    Object? body,
    Encoding? encoding,
  }) : this(
         HttpMethod.delete.value,
         uri,
         headers: headers,
         body: body,
         encoding: encoding,
       );

  /// A GET request to [uri].
  Request.get(
    Uri uri, {
    Map<String, Object>? headers,
    Object? body,
    Encoding? encoding,
  }) : this(
         HttpMethod.get.value,
         uri,
         headers: headers,
         body: body,
         encoding: encoding,
       );

  /// A PATCH request to [uri].
  Request.patch(
    Uri uri, {
    Map<String, Object>? headers,
    Object? body,
    Encoding? encoding,
  }) : this(
         HttpMethod.patch.value,
         uri,
         headers: headers,
         body: body,
         encoding: encoding,
       );

  /// A POST request to [uri].
  Request.post(
    Uri uri, {
    Map<String, Object>? headers,
    Object? body,
    Encoding? encoding,
  }) : this(
         HttpMethod.post.value,
         uri,
         headers: headers,
         body: body,
         encoding: encoding,
       );

  /// A PUT request to [uri].
  Request.put(
    Uri uri, {
    Map<String, Object>? headers,
    Object? body,
    Encoding? encoding,
  }) : this(
         HttpMethod.put.value,
         uri,
         headers: headers,
         body: body,
         encoding: encoding,
       );

  /// A request read from [_source], whose route captured [_params], and
  /// which every [Router.mount] above it moved to [_handlerPath].
  Request._(this._source, [this._params = const {}, this._handlerPath]);

  /// The parameters the innermost route captured, by name.
  final Map<String, String> _params;

  /// The part of the requested path the mounts above this request took,
  /// written as shelf writes a handler path, such as `/users/` or
  /// `/users`, or null when it is the one of [_source].
  ///
  /// A mount does not build a request of its own, which would copy the
  /// headers of the source: it notes the path here, and [url],
  /// [_routingPath] and the request shelf code receives read it.
  final String? _handlerPath;

  /// The [url] of this request, kept once read.
  Uri? _url;

  /// What this request reads of the message the client sent.
  final _RequestSource _source;

  /// The text [body] read and keeps, null before the first read.
  ///
  /// The requests a router derives from this one carry it, and so does the
  /// request shelf code receives (`_shelfRequestOf`), so that shelf code
  /// which hands the request back to scribe leaves it readable.
  Completer<String>? _keptText;

  @override
  Completer<String>? get _kept => _keptText ?? _source.keptText;

  /// The largest body a read of a request may take before an endpoint
  /// sets its own bound, 16 MiB unless a project changes it.
  ///
  /// A middleware above the endpoints does not know which route will
  /// answer, so it reads within this bound, sixteen times the default
  /// [Endpoint.maxBodyBytes]: room for a middleware that checks the
  /// signature of a large payload, and still a ceiling on what one request
  /// makes the server hold. `requestScope` drops an unread body within it
  /// too. A route that takes larger uploads raises its own
  /// [Endpoint.maxBodyBytes]; a middleware that gathers such an upload
  /// before the route needs this raised as well, once, before the server
  /// starts.
  ///
  /// ```dart
  /// Request.defaultMaxBodyBytes = 64 << 20; // 64 MiB
  /// ```
  static int defaultMaxBodyBytes = 16 << 20;

  /// The longest a read of a request body may take before an endpoint sets
  /// its own deadline, thirty seconds unless a project changes it; the
  /// default of [Endpoint.bodyTimeout] too.
  ///
  /// `requestScope` drops an unread body within it as well, so a client
  /// that sends its body a byte at a time is cut off past it, whatever
  /// route it asked for.
  ///
  /// ```dart
  /// Request.defaultBodyTimeout = const Duration(seconds: 10);
  /// ```
  static Duration defaultBodyTimeout = const Duration(seconds: 30);

  /// The largest body this request may carry, in bytes, or null for
  /// [defaultMaxBodyBytes]: the [Endpoint.maxBodyBytes] of the endpoint the
  /// request reached, which [Endpoints] sets before the endpoint reads
  /// anything.
  ///
  /// Every read of the body honours it, [body], [json], [formData] and
  /// [bytes] alike, so a route that reads its request itself, a form with
  /// files say, holds no more than its bound: a declared `Content-Length`
  /// over it is a [Refusal.tooLarge] before a byte is read, and a body
  /// sent in chunks is stopped as soon as it passes it.
  int? _maxBodyBytes;

  /// How long a read of the body may take, or null for
  /// [defaultBodyTimeout]: the [Endpoint.bodyTimeout] of the endpoint the
  /// request reached, which [Endpoints] sets with [_maxBodyBytes].
  Duration? _bodyTimeout;

  /// The body within [_maxBodyBytes] and [_bodyTimeout], as its bytes
  /// arrive: refused at once when the declared `Content-Length` is over the
  /// bound, and counted as it arrives otherwise, since a middleware may have
  /// replaced the body and left the length it declared.
  @override
  Stream<List<int>> _readBody() {
    final maxBytes = _maxBodyBytes ?? defaultMaxBodyBytes;
    if (_declaredOver(maxBytes)) return Stream.error(_tooLarge(maxBytes));
    return _within(_takeBody(), maxBytes, _bodyTimeout ?? defaultBodyTimeout);
  }

  /// The body read whole as text, within [_maxBodyBytes] and
  /// [_bodyTimeout], with the same refusals as [_readBody].
  @override
  Future<String> _readBodyText() async {
    final maxBytes = _maxBodyBytes ?? defaultMaxBodyBytes;
    if (_declaredOver(maxBytes)) throw _tooLarge(maxBytes);
    final bytes = await _gathered(
      _takeBody(),
      maxBytes,
      _bodyTimeout ?? defaultBodyTimeout,
    );
    return _bodyText(bytes, headers);
  }

  /// Whether the `Content-Length` this request declares is over
  /// [maxBytes], which refuses it before a byte is read.
  bool _declaredOver(int maxBytes) {
    final length = _source.contentLength;
    return length != null && length > maxBytes;
  }

  /// The body of [_source], which then knows it was handed out.
  Stream<List<int>> _takeBody() => _source.read();

  /// Reads and drops what is left of the body when nothing read it,
  /// within [_maxBodyBytes] and [_bodyTimeout]: the reading, which
  /// completes once the body is gone or cut off past either, or null when
  /// there is nothing to wait for, so that the request of a `GET` does not
  /// even wait a turn of the event loop.
  ///
  /// dart:io drains an unread body itself before it writes the response,
  /// with no bound and no deadline: a client that declares a body and
  /// sends it a byte at a time holds its connection for as long as it
  /// likes, whatever the route answered, and one that sends gigabytes
  /// makes the server read them all. Reading the body here takes that
  /// drain away from dart:io. A body that arrives in time leaves the
  /// connection open for the next request; one past the deadline or the
  /// bound is cut off, and dart:io closes its connection without the
  /// response, which a client that slow or that large does not wait for.
  /// A body declared over the bound is not waited for: the response goes
  /// at once, and dart:io closes the connection after it, since the body
  /// was not read whole. A request without a body, every `GET` in
  /// practice, costs two header lookups. A body that code outside scribe
  /// read, shelf code that held the request, shows only as a [StateError]
  /// on a second read, which is why it is caught. A request the engine
  /// received is never drained here: the engine reads and drops an unread
  /// body itself while the answer goes, within its own bounds.
  Future<void>? _discardUnread() {
    if (_source is _EngineSource || !_source.carriesBody) return null;
    if (_source.bodyTaken) return null;
    final Stream<List<int>> rest;
    try {
      rest = _takeBody();
      // ignore: avoid_catching_errors
    } on StateError {
      return null;
    }
    final maxBytes = _maxBodyBytes ?? defaultMaxBodyBytes;
    final drained = _within(
      rest,
      maxBytes,
      _bodyTimeout ?? defaultBodyTimeout,
    ).drain<void>().catchError((Object _) {});
    return _declaredOver(maxBytes) ? null : drained;
  }

  @override
  void _keepBody(Completer<String> body) => _keptText = body;

  /// The connection this request arrived on: the remote address and port,
  /// and the local port.
  ///
  /// Only a request a server received has one; reading it on a request
  /// built by a test throws.
  HttpConnectionInfo get connectionInfo => _source.connectionInfo!;

  /// The part of the requested URL that the current handler sees: the path
  /// after every mount prefix, without its leading slash, and the query.
  ///
  /// For `GET /users/42?full=true` reaching a router mounted at `/users`,
  /// this is `42?full=true`.
  Uri get url {
    final requested = _source.requestedUri;
    return _url ??= Uri(
      path: requested.path.substring(
        (_handlerPath ?? _source.handlerPath).length,
      ),
      query: requested.query,
    );
  }

  /// The path a [Router] matches its routes against: the path of [url]
  /// after a slash, read from the requested path without building [url].
  ///
  /// The handler path of a request ends with a slash unless it is the
  /// whole path, so what follows it, slash included, is the path a mount
  /// left; a request mounted on its whole path is at `/`.
  ///
  /// ```dart
  /// // GET /users/42 inside a mount of /users
  /// request._routingPath; // /42
  /// ```
  String get _routingPath {
    final path = _source.requestedUri.path;
    final handlerPath = _handlerPath ?? _source.handlerPath;
    if (handlerPath.length >= path.length) return '/';
    return path.substring(handlerPath.length - 1);
  }

  /// This request with [bytes], its body read whole, as a body to read
  /// again, within the bound and the deadline the endpoint set on this
  /// one.
  ///
  /// A reader that had to gather the body before the route, to hash it
  /// say, hands the route this copy, since the body of this one can be
  /// read only once.
  Request _withBody(List<int> bytes) =>
      Request._(_source.changed(body: bytes), _params, _handlerPath)
        .._maxBodyBytes = _maxBodyBytes
        .._bodyTimeout = _bodyTimeout;

  /// This request with the [params] of a route, still under the mounts
  /// above it, with the text [body] kept.
  Request _routedWith(Map<String, String> params) =>
      Request._(_source, params, _handlerPath).._keptText = _keptText;

  /// This request inside a mount that took the requested path up to
  /// [length], with [params] as the parameters of its pattern.
  ///
  /// The handler path follows the rule of shelf: it ends with a slash
  /// unless it is the whole requested path. The text [body] kept goes
  /// along.
  Request _mountedAt(int length, Map<String, String> params) {
    final path = _source.requestedUri.path;
    return Request._(
      _source,
      params,
      _handlerPathOf(path, path.substring(0, length)),
    ).._keptText = _keptText;
  }

  /// [taken], the part of the requested [path] a mount or a copy took, as
  /// a handler path: with a slash at its end unless it is the whole path.
  ///
  /// Throws an [ArgumentError] when [taken] is not a prefix of [path].
  static String _handlerPathOf(String path, String taken) {
    final handlerPath = taken.length == path.length || taken.endsWith('/')
        ? taken
        : '$taken/';
    if (!path.startsWith(handlerPath)) {
      throw ArgumentError(
        'handlerPath "$handlerPath" must be a prefix of requestedUri path '
        '"$path"',
      );
    }
    return handlerPath;
  }

  /// The URL the client requested, whole, whatever mount the request went
  /// through.
  Uri get uri => _source.requestedUri;

  /// The headers of this request, with case-insensitive names, and values
  /// of a repeated header joined by commas.
  ///
  /// The map cannot be modified; [copyWith] makes a request with other
  /// headers.
  @override
  Map<String, String> get headers => _source.headers;

  /// The method of this request.
  ///
  /// Throws when the client sent a method outside [HttpMethod], such as
  /// `TRACE`; a [Router] answers those with 405 before any route reads
  /// this.
  HttpMethod get method {
    return _supportedMethod ?? (throw _UnsupportedHttpMethod(_source.method));
  }

  /// The method of this request, or null when it is outside [HttpMethod].
  HttpMethod? get _supportedMethod => HttpMethod.tryParse(_source.method);

  /// The path parameters the innermost [Router] captured, by name, empty
  /// when it captured none.
  ///
  /// The values are as they appear in the path, still percent-encoded. The
  /// map cannot be modified.
  Map<String, String> get params {
    return _params.isEmpty ? _emptyParams : UnmodifiableMapView(_params);
  }

  /// A copy of this request with [headers] added or replaced, the mount
  /// prefix moved to [path], or another [body].
  ///
  /// A header set to null is removed, whatever the case of its name.
  /// [path] must be a prefix of [url]: the part it names moves out of
  /// [url], and an [ArgumentError] says when it is not one. A copy with
  /// another [body] forgets the text [body] kept, and the bound and the
  /// deadline the endpoint set on the body of this one; a copy with the
  /// same body keeps all three, and shares the body itself, so it can be
  /// read once between the two.
  ///
  /// ```dart
  /// final request = Request.get(Uri.parse('http://localhost/items/7'));
  /// request.copyWith(path: 'items').url; // 7
  /// ```
  Request copyWith({
    Map<String, Object?>? headers,
    String? path,
    Object? body,
  }) {
    final handlerPath = _handlerPath ?? _source.handlerPath;
    final copy = Request._(
      headers == null && body == null
          ? _source
          : _source.changed(headers: headers, body: body),
      _params,
      path == null
          ? _handlerPath
          : _handlerPathOf(_source.requestedUri.path, '$handlerPath$path'),
    );
    if (body != null) return copy;
    return copy
      .._keptText = _keptText
      .._maxBodyBytes = _maxBodyBytes
      .._bodyTimeout = _bodyTimeout;
  }
}

/// Reads and drops what is left of the body of [request] when nothing read
/// it, within its bound and its deadline, as `requestScope` does after
/// each request: the reading to wait for, or null when there is none
/// (`Request._discardUnread`).
///
/// ```dart
/// final response = await handler(context);
/// if (discardUnreadBody(context.request) case final reading?) {
///   await reading;
/// }
/// ```
@internal
Future<void>? discardUnreadBody(Request request) => request._discardUnread();
