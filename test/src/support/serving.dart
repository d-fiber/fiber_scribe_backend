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

import 'dart:convert';
import 'dart:io';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';

/// The body of the 404 of a path no route serves, the JSON the engine
/// answers and that scribe's own routers answer too.
const missingBody = '{"error":{"kind":"missing","message":"Route not found."}}';

/// The body of the 405 of a method a route does not answer, or one the
/// engine does not know, the JSON the engine answers and that scribe's own
/// routers answer too.
const methodNotAllowedBody =
    '{"error":{"kind":"methodNotAllowed",'
    '"message":"This route does not answer this method."}}';

/// A handler that hands a request whose path is one of [routes] to its
/// handler, and answers [RouteTable.routeNotFound] to any other.
///
/// A [RouteTable] serves the classes of `routes/`; a test that answers with
/// a bare [Handler] on a fixed path, a socket or a framing probe, serves it
/// with this.
///
/// ```dart
/// final handler = routesByPath({'/raw': (context) => Response(body: 'raw')});
/// ```
Handler routesByPath(Map<String, Handler> routes) {
  return (context) {
    final handler = routes[context.request.uri.path];
    return handler == null ? RouteTable.routeNotFound : handler(context);
  };
}

/// What a client received from a server started by [send].
final class Reply {
  /// The reply with [status], [headers] and [body], and the [cookies] its
  /// `Set-Cookie` headers set, one per header.
  const Reply(this.status, this.headers, this.body, [this.cookies = const []]);

  /// The status code of the response.
  final int status;

  /// The headers of the response, by lower-case name, repeated values
  /// joined by commas.
  final Map<String, String> headers;

  /// The body of the response, decoded as UTF-8.
  final String body;

  /// The value of each `Set-Cookie` header of the response, in order, kept
  /// apart since a cookie cannot be joined to another by a comma.
  final List<String> cookies;
}

/// Serves [handler] on a free loopback port, sends it one [method] request
/// for [path], and returns what came back once the server is closed.
///
/// Going through the engine is the only way a test reaches a
/// [RequestContext], whose constructor is private, and it exercises what a
/// real client sees: the status, the headers the engine adds, the body as
/// it was written.
///
/// ```dart
/// final reply = await send((context) => Response(body: 'hi'), 'GET', '/');
/// reply.body; // hi
/// ```
Future<Reply> send(
  Handler handler,
  String method,
  String path, {
  Map<String, String> headers = const {},
  String? body,
  String? poweredByHeader,
}) async {
  final server = await serve(
    handler,
    InternetAddress.loopbackIPv4,
    0,
    poweredByHeader: poweredByHeader,
  );
  final client = HttpClient();
  try {
    final request = await client.open(
      method,
      server.address.host,
      server.port,
      path,
    );
    headers.forEach(request.headers.set);
    if (body != null) request.write(body);
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    final received = <String, String>{};
    response.headers.forEach(
      (name, values) => received[name] = values.join(','),
    );
    return Reply(
      response.statusCode,
      received,
      text,
      response.headers[HttpHeaders.setCookieHeader] ?? const [],
    );
  } finally {
    client.close(force: true);
    await server.close(force: true);
  }
}
