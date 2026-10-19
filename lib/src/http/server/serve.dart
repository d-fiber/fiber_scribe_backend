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

/// Starts an HTTP server on [address] and [port] that answers every
/// request with [handler].
///
/// [address] is an [InternetAddress] or a host name, as for
/// [HttpServer.bind]. Each response carries an `X-Powered-By` header with
/// [poweredByHeader] when it is given, and none by default: the header
/// tells a scanner which framework to try its known flaws on, and tells a
/// client nothing it needs. Each response also carries
/// `X-XSS-Protection: 0` where dart:io would write `1; mode=block`: the
/// filter that value turns on in older browsers is gone from current
/// ones, and where it remains it can be made to blank or leak parts of a
/// page, so the value that turns it off is the safe one. With
/// [securityContext] the server speaks HTTPS, and with [shared] several
/// isolates can bind the same port.
/// A handler that throws answers 500 and the error is logged
/// ([failedRequest]), so one request never stops the server. A response
/// with a header dart:io refuses to write answers 500 too ([_sendable]).
///
/// Every error of the server goes through the log of scribe, masked
/// (`Redaction`), and never to the standard output or the standard error
/// as it is: an error a route leaves behind in a future nobody awaits, the
/// failure to write a response, or a handler that answers a request it
/// handed over as a WebSocket ([_escaped], [_answering]). shelf_io writes
/// such errors itself, with the text of the error and the query of the
/// request in clear, so a database password in the text of an error would
/// reach the logs of the host unmasked.
///
/// A connection is bounded in time and the requests in number. A
/// connection that sends nothing for [serverIdleTimeout], two minutes, is
/// closed within twice that, and so is one whose headers are still not
/// whole: dart:io counts a connection as idle until the headers of its
/// request have all arrived, and offers no other bound on them. Past
/// [maxConcurrentRequests] requests in the hands of [handler] at once, a
/// request is answered 503 with `Retry-After: 1` without reaching it, so a
/// burst the server cannot keep up with is refused at once instead of
/// piling up in memory until the process falls ([_RequestGate]); null
/// lifts the cap. The count is per server, so per isolate, and a request
/// that `requestDeadline()` answered 503 counts until its route settles
/// ([holdRequestSlot]).
///
/// A request whose address dart:io builds wrong from its `Host`,
/// `X-Forwarded-Host` or `X-Forwarded-Proto` header is answered 400
/// before any handler ([_misaddressed]).
///
/// With `SCRIBE_ENGINE=1` ([servesOnEngine]), the engine of `scribe/core/`
/// serves instead of shelf_io, every request going to [handler], and the
/// [HttpServer] returned stands for it: its port and address, and its
/// `close`, which shuts the engine down. The engine gives the same
/// answers in front of [handler], the 503 of the cap, the 400 of a bad
/// `Host`, the 405 of an unknown method, with a JSON body where shelf_io
/// writes text, and takes no [securityContext].
///
/// ```dart
/// final server = await serve(
///   (context) => Response(body: 'hi'),
///   InternetAddress.anyIPv6,
///   8080,
/// );
/// ```
Future<HttpServer> serve(
  Handler handler,
  Object address,
  int port, {
  String? poweredByHeader,
  SecurityContext? securityContext,
  bool shared = false,
  int? maxConcurrentRequests = defaultMaxConcurrentRequests,
}) async {
  if (servesOnEngine()) {
    return _serveOnEngine(
      handler,
      address,
      port,
      poweredByHeader: poweredByHeader,
      securityContext: securityContext,
      shared: shared,
      maxConcurrentRequests: maxConcurrentRequests,
    );
  }
  final gate = _RequestGate(maxConcurrentRequests);
  final server = await (securityContext == null
      ? HttpServer.bind(address, port, shared: shared)
      : HttpServer.bindSecure(address, port, securityContext, shared: shared));
  server
    ..idleTimeout = serverIdleTimeout
    ..defaultResponseHeaders.set('x-xss-protection', '0');
  final answering = _answering(handler, gate);
  runZonedGuarded(
    () => server.listen((request) {
      if (_misaddressed(request)) {
        unawaited(_refuseAddress(request, poweredByHeader));
      } else {
        unawaited(_handle(request, answering, poweredByHeader));
      }
    }),
    _escaped,
  );
  return server;
}

/// Hands [request] to shelf_io, which answers it with [answering], in a
/// zone that says its body is chunked when it is ([_chunkedKey]).
Future<void> _handle(
  HttpRequest request,
  shelf.Handler answering,
  String? poweredByHeader,
) {
  Future<void> handle() => shelf_io.handleRequest(
    request,
    answering,
    poweredByHeader: poweredByHeader,
  );
  if (!request.headers.chunkedTransferEncoding) return handle();
  return runZoned(handle, zoneValues: {_chunkedKey: true});
}

/// The key under which the zone of a request [serve] hands to shelf_io
/// holds `true` when its body is chunked.
///
/// shelf_io drops the `Transfer-Encoding` header of the requests it hands
/// over, so a chunked body, which has no `Content-Length` either, looks
/// like no body at all (`_ShelfSource.carriesBody`): a client that sends one a chunk
/// at a time, to a `GET` say, would hold its connection while dart:io
/// drains it without bound. Only a chunked request pays for the zone.
final _chunkedKey = Object();

/// Whether dart:io builds the address of [request] in a way the routes
/// must not see: one it cannot parse, one with a scheme other than `http`
/// and `https`, or one whose path or query is not the one the request
/// line asked for.
///
/// dart:io builds the address from the text of the `X-Forwarded-Proto`,
/// `X-Forwarded-Host` and `Host` headers placed before the request line,
/// and parses the whole. `X-Forwarded-Proto: https, http`, which a chain
/// of proxies writes, does not parse, and shelf_io answered it 500 with a
/// line on the standard error; `X-Forwarded-Host: x/admin?`, which any
/// client sends when the proxy in front does not overwrite it, turned
/// `GET /` into a request for `/admin`, past whatever the proxy checks on
/// the path (both reproduced with Dart 3.12.2 on 2026-10-11). The address
/// is kept by dart:io once built, so shelf_io reads it again for nothing.
bool _misaddressed(HttpRequest request) {
  try {
    final requested = request.requestedUri;
    final asked = request.uri;
    return (requested.scheme != 'http' && requested.scheme != 'https') ||
        requested.path != asked.path ||
        requested.query != asked.query;
  } on FormatException {
    return true;
  }
}

/// Answers [request] 400, as shelf_io answers a request it cannot read,
/// with [poweredByHeader] when it is set, and without a word on the
/// standard error.
///
/// The body of the request is not waited for, as [_leaveUnread] does for
/// the 503 of a server at its cap.
Future<void> _refuseAddress(
  HttpRequest request,
  String? poweredByHeader,
) async {
  if (request.contentLength > 0 || request.headers.chunkedTransferEncoding) {
    request.listen(null, onError: (Object _) {});
  }
  final response = request.response
    ..statusCode = HttpStatus.badRequest
    ..headers.contentType = ContentType.text;
  if (poweredByHeader != null) {
    response.headers.set('x-powered-by', poweredByHeader);
  }
  response.write('Bad Request');
  await response.close();
}

/// The shelf handler [serve] answers with: [handler], whose failures are
/// answered 500 and logged, and whose responses are checked before they
/// are written.
///
/// A request [gate] does not let in is answered 503 at once, and its body
/// is never read ([_leaveUnread]). Any other request has what is left of
/// its body read and dropped once [handler] answered, within
/// [Request.defaultMaxBodyBytes] and [Request.defaultBodyTimeout]
/// (`Request._discardUnread`), before the response goes: `requestScope()`
/// does so for the routes, but the probes of `/_health`, `/_metrics`, the
/// files of `public/` and the reserve of `/_alchemy` answer outside it,
/// and dart:io would otherwise wait for the whole body before it writes
/// their response, with no bound and no deadline, so a client that
/// declares a megabyte and sends it a byte at a time would hold its
/// connection for as long as it liked. A body `requestScope()` already
/// dropped costs a lookup here.
shelf.Handler _answering(Handler handler, _RequestGate gate) {
  final shelfHandler = _toShelfHandler(handler);
  return (request) async {
    if (!gate.enter()) {
      _leaveUnread(request);
      return _busy();
    }
    final slot = _Slot(gate);
    try {
      final response = await runZoned(
        () => _checked(shelfHandler, request),
        zoneValues: {_slotKey: slot},
      );
      if (Request._(_ShelfSource(request))._discardUnread()
          case final reading?) {
        await reading;
      }
      return response;
    } finally {
      slot.release();
    }
  };
}

/// The key under which the zone of a request [serve] let in holds its
/// [_Slot].
final _slotKey = Object();

/// The place a request takes under the cap of [serve], given back to its
/// [_RequestGate] once the request is answered and every holder
/// [holdRequestSlot] gave let go of it.
final class _Slot {
  /// The place of one request under [_gate], held by the request alone.
  _Slot(this._gate);

  /// The gate this place is taken from.
  final _RequestGate _gate;

  /// How many hold this place: the request until it is answered, and
  /// each work that outlives the answer.
  var _holders = 1;

  /// Counts one more holder.
  void _hold() => _holders++;

  /// Lets go of this place for one holder, and gives it back to [_gate]
  /// once none is left.
  void release() {
    if (--_holders == 0) _gate.leave();
  }
}

/// Keeps the place the current request takes under the cap of [serve]
/// until the function it returns is called: the release, to call once.
///
/// `requestDeadline()` answers a request 503 when its route is late, but
/// cannot stop the route, which goes on with its memory and its
/// connections to the services. Counted as done at the 503, it would let
/// a new request in for each late one, and a service that hangs would
/// pile up routes past `MAX_CONCURRENT_REQUESTS`; so the deadline holds
/// the place at the 503 and releases it when the route settles. Outside
/// a request [serve] let in, the place is a server without a cap, and the
/// release does nothing.
///
/// ```dart
/// final release = holdRequestSlot();
/// work.whenComplete(release);
/// ```
@internal
void Function() holdRequestSlot() {
  final slot = Zone.current[_slotKey];
  if (slot is! _Slot) return _releaseNothing;
  slot._hold();
  return slot.release;
}

/// The release of a place [holdRequestSlot] did not take.
void _releaseNothing() {}

/// The response [shelfHandler] gives [request], checked before it is
/// written, or the 500 of [failedRequest] when it throws.
///
/// It keeps shelf_io from ever writing an error itself. A handler that
/// throws [shelf.HijackException] without handing the request over is
/// answered 500 through [failedRequest], and one that hands it over and
/// still returns a response is logged with its method and path, the
/// response dropped, where shelf_io would print the URL with its query and
/// every header of the response, cookies included.
Future<shelf.Response> _checked(
  shelf.Handler shelfHandler,
  shelf.Request request,
) async {
  try {
    final response = await shelfHandler(request);
    if (!request.canHijack) {
      _serveLog.error(
        'a handler answered a request it handed over, response dropped',
        fields: {'method': request.method, 'path': request.requestedUri.path},
      );
      throw const shelf.HijackException();
    }
    return _sendable(response);
  } on shelf.HijackException catch (error, stackTrace) {
    if (!request.canHijack) rethrow;
    return _shelfResponseOf(
      failedRequest(Request._(_ShelfSource(request)), error, stackTrace),
    );
  } on Object catch (error, stackTrace) {
    return _shelfResponseOf(
      failedRequest(Request._(_ShelfSource(request)), error, stackTrace),
    );
  }
}

/// Keeps dart:io from waiting for the body of [request] before it sends
/// the answer, and has the connection closed once the answer is sent.
///
/// dart:io drains a body nothing listens to before it writes the
/// response, with no bound and no deadline. Listening to it, and dropping
/// what comes, lets the answer go at once; dart:io then closes the
/// connection after it, since the body was not read whole, so what is
/// read is what arrives while the answer is written. Cancelling the
/// subscription instead would close the connection before the answer.
/// A server at its cap answers so: reading the body of a request it
/// refuses would spend on it what the cap is there to save. A request
/// without a body, every `GET` in practice, keeps its connection.
void _leaveUnread(shelf.Request request) {
  if (_ShelfSource(request).carriesBody) {
    request.read().listen(null, onError: (Object _) {});
  }
}

/// The most requests [serve] lets its handler hold at once unless told
/// otherwise, 1024 per server, so per isolate.
///
/// A route holds its body, up to its bound, and what it builds while it
/// runs; 1024 requests of a mebibyte each stay around a gigabyte, which a
/// server of one core rarely has to spare, while a burst of more than a
/// thousand requests in flight on one isolate already waits on something
/// slower than the server. A server whose routes are light and slow, such
/// as long polls, raises it with `MAX_CONCURRENT_REQUESTS`.
const defaultMaxConcurrentRequests = 1024;

/// How long [serve] keeps a connection that sends nothing, two minutes,
/// the idle timeout of its [HttpServer].
///
/// It is set rather than left to dart:io so that it holds whatever the
/// default of the SDK becomes. The proxy in front of the server must close
/// an idle connection first, or it may send a request on a connection the
/// server is closing and answer 502: two minutes outlasts the 60 seconds
/// of an AWS load balancer and matches the two minutes Caddy keeps an idle
/// connection to the server. A shorter time would bound slow headers more
/// tightly, at the price of those 502; a proxy bounds them anyway, and
/// dart:io closes a connection whose headers are not whole within twice
/// this time.
///
/// ```dart
/// (await serve(handler, InternetAddress.anyIPv4, 8080)).idleTimeout;
/// // 2 minutes
/// ```
const serverIdleTimeout = Duration(minutes: 2);

/// The 503 of a request [serve] refuses at its cap of concurrent requests,
/// which asks the client to come back in a second.
shelf.Response _busy() => shelf.Response(
  HttpStatus.serviceUnavailable,
  body: 'Service Unavailable',
  headers: {
    HttpHeaders.contentTypeHeader: 'text/plain',
    HttpHeaders.retryAfterHeader: '1',
  },
);

/// The count of the requests a server has in the hands of its handler,
/// which lets one more in only under a cap.
///
/// Each request the handler holds keeps its body, up to the bound of its
/// route, and whatever the route builds, so a burst larger than the server
/// can answer would grow its memory until the process is killed, taking
/// every request in flight with it. Refusing past the cap keeps the
/// requests already in at their speed. It warns once when the cap is
/// reached, and again only after the count fell back under half of it, so
/// a long burst writes one line rather than one per refusal.
///
/// ```dart
/// final gate = _RequestGate(1024);
/// if (!gate.enter()) return _busy();
/// try { ... } finally { gate.leave(); }
/// ```
final class _RequestGate {
  /// A gate that lets at most [_max] requests in at once, or any number
  /// when it is null.
  ///
  /// Throws an [ArgumentError] when [_max] is under one, which would
  /// refuse every request.
  _RequestGate(this._max) {
    if (_max case final max? when max < 1) {
      throw ArgumentError.value(
        max,
        'maxConcurrentRequests',
        'must be 1 or more',
      );
    }
  }

  /// The most requests let in at once, or null for no cap.
  final int? _max;

  /// The requests let in and not done yet.
  var _inside = 0;

  /// Whether the cap was reached and said so, until the count falls under
  /// half of it.
  var _warned = false;

  /// Whether one more request may go in, counting it when it may.
  bool enter() {
    final max = _max;
    if (max != null && _inside >= max) {
      if (!_warned) {
        _warned = true;
        _serveLog.warning(
          'too many requests at once, answering 503',
          fields: {'maxConcurrentRequests': max},
        );
      }
      return false;
    }
    if (_warned && max != null && _inside < max ~/ 2) _warned = false;
    _inside++;
    return true;
  }

  /// Counts a request [enter] let in as done.
  void leave() => _inside--;
}

/// Logs [error], which escaped the handling of a request, masked, in the
/// log of scribe.
///
/// [serve] runs the server in a zone that hands it every error nothing
/// caught: a future a route started without awaiting it that fails, a
/// response whose body fails while it is written, a client gone before the
/// end of its response. The request was answered, or cannot be any more,
/// so the server goes on.
void _escaped(Object error, StackTrace stackTrace) {
  _serveLog.error(
    'an error escaped the handling of a request',
    error: error,
    stackTrace: stackTrace,
  );
}

/// The log of the errors [serve] meets.
const _serveLog = Logger('http');

/// The 500 a request is answered when its handler threw [error], the
/// failure logged with the method and the path of [request].
///
/// shelf_io writes such a failure itself on the standard error, the text
/// of the error and the query of the request as they are, so a password in
/// the text of a database error, or a token in a query, would reach the
/// logs of the host in clear. The log of scribe masks both (`Redaction`),
/// writes the path without its query, and, inside the scope of a request,
/// its identifier, which the 500 of `requestScope()` sends back. The
/// answer says nothing of the error: it is the refusal of kind `internal`
/// the engine answers when a route fails on its side,
/// `{"error":{"kind":"internal","message":"Internal Server Error"}}`, so
/// the SDK gives both the same case.
///
/// ```dart
/// } on Object catch (error, stackTrace) {
///   return failedRequest(context.request, error, stackTrace);
/// }
/// ```
@internal
Response failedRequest(Request request, Object error, StackTrace stackTrace) {
  _serveLog.error(
    'a handler failed, answered 500',
    fields: {'method': request._source.method, 'path': request.uri.path},
    error: error,
    stackTrace: stackTrace,
  );
  return _internalError();
}

/// The 500 of [failedRequest] and of a response the engine path cannot
/// send, the refusal of kind `internal` the engine itself answers, built
/// for each failure since a body is read once.
Response _internalError() => Response.json(
  statusCode: HttpStatus.internalServerError,
  body: const {
    'error': {'kind': 'internal', 'message': 'Internal Server Error'},
  },
);

/// [response] when dart:io can write each of its headers, and a 500
/// otherwise, with the name of the first header it cannot write logged.
///
/// dart:io refuses a header name outside the token characters of RFC 9110
/// and a value with a byte outside visible ASCII, space and tab: a line
/// break, which would split the response, a NUL, or a letter such as `é`
/// in a file name or a redirect. It refuses by throwing while shelf_io
/// writes the headers, after the status is set, so the response would
/// never be finished and the connection would stay open with no answer
/// until the client gives up: a route that copies a query parameter into
/// a header would let anyone hold connections that way. The check reads
/// every header once, about 0.3 µs for a response of three headers, and
/// the 500 says nothing of the header.
///
/// ```dart
/// _sendable(shelf.Response.ok('', headers: {'x-v': 'a\r\nb'}));
/// // a 500 Internal Server Error
/// ```
shelf.Response _sendable(shelf.Response response) {
  final refused = _unsendableHeader(response.headersAll);
  if (refused == null) return response;
  _logUnsendable(refused);
  return shelf.Response.internalServerError();
}

/// The name of the first of [headers] a server cannot write, `an invalid
/// name` for a name that is not a token, or null when it can write them
/// all: the check of [_sendable], which the engine path makes too, before
/// the engine sees a header it would refuse with a 500 that says nothing
/// to the log of scribe.
///
/// ```dart
/// _unsendableHeader({'x-v': ['a\r\nb']}); // x-v
/// ```
String? _unsendableHeader(Map<String, List<String>> headers) {
  for (final MapEntry(key: name, value: values) in headers.entries) {
    if (!_isToken(name)) return 'an invalid name';
    if (!values.every(_isFieldValue)) return name;
  }
  return null;
}

/// Logs that the header [refused] could not be sent and the answer became
/// a 500, naming the header and never its value.
void _logUnsendable(String refused) {
  _serveLog.error(
    'a response header cannot be sent, answered 500 instead',
    fields: {'header': refused},
  );
}

/// Whether dart:io writes [name] as a header name: every character an
/// ASCII one above the space, outside the separators `()<>@,;:\"/[]?={}`.
bool _isToken(String name) {
  for (var index = 0; index < name.length; index++) {
    final unit = name.codeUnitAt(index);
    if (unit <= 0x20 || unit >= 0x80 || _separators[unit]) return false;
  }
  return true;
}

/// Whether each ASCII character, by code unit, is one a header name may
/// not hold although it is visible.
final _separators = List<bool>.generate(
  0x80,
  r'()<>@,;:\"/[]?={}'.codeUnits.contains,
  growable: false,
);

/// Whether dart:io writes [value] as a header value: every character a
/// visible ASCII one, a space or a tab.
bool _isFieldValue(String value) {
  for (var index = 0; index < value.length; index++) {
    final unit = value.codeUnitAt(index);
    if ((unit < 0x20 && unit != 0x09) || unit >= 0x80) return false;
  }
  return true;
}
