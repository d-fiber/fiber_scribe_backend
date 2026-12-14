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

/// Starts the engine of `scribe/core/` on [address] and [port], every
/// request going to [handler].
///
/// It is the server of a test or of a server written by hand; the server
/// of a project starts the engine itself, with a table of its routes
/// (`ScribeServer`). [address] is an [InternetAddress] or a host name, as
/// for [HttpServer.bind], and [shared] lets several processes listen on
/// the same port (`SO_REUSEPORT`).
///
/// The engine answers what reaches no handler, each with the JSON body of
/// its refusal (`{"error":{"kind":...,"message":...}}`): a method outside
/// [HttpMethod] 405, a `Host` it cannot read 400, and a request past
/// [maxConcurrentRequests] at once 503 with `Retry-After: 1`, without
/// waiting for its body, so a burst the server cannot keep up with is
/// refused at once instead of piling up in memory. It bounds every
/// connection: two minutes without a byte close it, the arrival of the
/// headers included. Each response carries `X-Content-Type-Options`,
/// `X-Frame-Options` and `X-XSS-Protection: 0`, and `X-Powered-By` only
/// with [poweredByHeader]: the header tells a scanner which framework to
/// try its known flaws on, and tells a client nothing it needs. The
/// client address and the scheme are read behind the proxies
/// `TRUSTED_PROXY_HOPS` counts in the open [Environment], the number
/// `requestScope()` reads.
///
/// A handler that throws answers 500 and the error is logged, masked
/// ([failedRequest]), so one request never stops the server, and an error
/// a route leaves in a future nobody awaits goes to the log of scribe, as
/// does the failure to write a response. Throws an [ArgumentError] when
/// [maxConcurrentRequests] is outside 1 to 65 536, and an
/// [engine.EngineStartError] when the engine cannot listen.
///
/// ```dart
/// final server = await serve(
///   (context) => Response(body: 'hi'),
///   InternetAddress.anyIPv6,
///   8080,
/// );
/// await server.close();
/// ```
Future<HttpServer> serve(
  Handler handler,
  Object address,
  int port, {
  String? poweredByHeader,
  bool shared = false,
  int maxConcurrentRequests = defaultMaxConcurrentRequests,
}) async {
  if (maxConcurrentRequests < 1 || maxConcurrentRequests > _engineMaxRequests) {
    throw ArgumentError.value(
      maxConcurrentRequests,
      'maxConcurrentRequests',
      'must be from 1 to $_engineMaxRequests',
    );
  }
  final bound = address is InternetAddress
      ? address
      : (await InternetAddress.lookup('$address')).first;
  return startEngine(
    settings: engine.EngineSettings(
      address: bound.address,
      port: port,
      reusePort: shared,
      maxConcurrentRequests: maxConcurrentRequests,
      trustedProxyHops: Environment.lookup<int>('TRUSTED_PROXY_HOPS'),
      poweredBy: poweredByHeader,
      fallback: true,
      accessLog: false,
      metricsPrefix: 'scribe',
    ),
    dispatch: EngineDispatch(const [], fallback: handler),
    address: bound,
  );
}

/// The highest cap of concurrent requests the engine accepts, 65 536.
const _engineMaxRequests = 65536;

/// The most requests [serve] lets its handler hold at once unless told
/// otherwise, 1024 per server.
///
/// A route holds its body, up to its bound, and what it builds while it
/// runs; 1024 requests of a mebibyte each stay around a gigabyte, which a
/// server of one core rarely has to spare, while a burst of more than a
/// thousand requests in flight on one isolate already waits on something
/// slower than the server. A server whose routes are light and slow, such
/// as long polls, raises it with `MAX_CONCURRENT_REQUESTS`.
const defaultMaxConcurrentRequests = 1024;

/// Logs [error], which escaped the handling of a request, masked, in the
/// log of scribe.
///
/// Every request runs in a zone that hands it every error nothing caught
/// ([EngineDispatch.guarded]), and the engine hands it what fails on its
/// side: a future a route started without awaiting it that fails, a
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

/// The log of the errors the server meets while it answers.
const _serveLog = Logger('http');

/// The 500 a request is answered when its handler threw [error], the
/// failure logged with the method and the path of [request].
///
/// A failure written as it is, the text of the error and the query of the
/// request, would carry a password in the text of a database error, or a
/// token in a query, to the logs of the host in clear. The log of scribe
/// masks both (`Redaction`),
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

/// The 500 of [failedRequest] and of a response the engine cannot send, the refusal of kind `internal` the engine itself answers, built
/// for each failure since a body is read once.
Response _internalError() => Response.json(
  statusCode: HttpStatus.internalServerError,
  body: const {
    'error': {'kind': 'internal', 'message': 'Internal Server Error'},
  },
);

/// The name of the first of [headers] the engine cannot write, `an invalid
/// name` for a name that is not a token, or null when it can write them
/// all.
///
/// The engine refuses a header name outside the token characters of RFC
/// 9110, an empty one included, a value with a byte outside visible ASCII,
/// space and tab: a line break, which would split the response, a NUL, a
/// DEL, or a letter such as `é` in a file name or a redirect, and a header
/// that frames the message or manages its connection ([_framing]), which
/// it writes itself. It answers 500 to most of them without a word to the
/// log of scribe, and the binding refuses a value with a DEL by throwing,
/// which left the request unanswered until its deadline; so the check runs
/// before, the request is answered 500 at once, and the log names the
/// header that a route copied from its input or set by habit.
///
/// ```dart
/// _unsendableHeader({'x-v': ['a\r\nb']}); // x-v
/// _unsendableHeader({'Connection': ['close']}); // Connection
/// ```
String? _unsendableHeader(Map<String, List<String>> headers) {
  for (final MapEntry(key: name, value: values) in headers.entries) {
    if (!_isToken(name)) return 'an invalid name';
    if (_framing.contains(name.toLowerCase())) return name;
    if (!values.every(_isFieldValue)) return name;
  }
  return null;
}

/// The headers the engine writes itself and refuses from a route, by
/// lower-case name: those that frame a message or manage its connection,
/// which would make the client read the bytes after the answer as another
/// one. `Content-Length` is not among them: the engine replaces it.
const _framing = {
  'transfer-encoding',
  'connection',
  'keep-alive',
  'upgrade',
  'te',
  'trailer',
  'proxy-connection',
};

/// Logs that the header [refused] could not be sent and the answer became
/// a 500, naming the header and never its value.
void _logUnsendable(String refused) {
  _serveLog.error(
    'a response header cannot be sent, answered 500 instead',
    fields: {'header': refused},
  );
}

/// Whether the engine writes [name] as a header name: at least one
/// character, each an ASCII one above the space and below DEL, outside the
/// separators `()<>@,;:\"/[]?={}`.
bool _isToken(String name) {
  if (name.isEmpty) return false;
  for (var index = 0; index < name.length; index++) {
    final unit = name.codeUnitAt(index);
    if (unit <= 0x20 || unit >= 0x7F || _separators[unit]) return false;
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

/// Whether the engine writes [value] as a header value: every character a
/// visible ASCII one, a space or a tab, DEL excluded.
bool _isFieldValue(String value) {
  for (var index = 0; index < value.length; index++) {
    final unit = value.codeUnitAt(index);
    if ((unit < 0x20 && unit != 0x09) || unit >= 0x7F) return false;
  }
  return true;
}
