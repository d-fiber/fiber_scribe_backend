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

import 'package:fiber_scribe_services/backend.dart';

import '../routing/pipeline.dart';
import '../runtime.dart';
import '../web_socket/route_socket.dart';

/// The middleware that runs each request inside its own [RequestScope].
///
/// The owner filter of the tables, the row-level security of Postgres and
/// the access log read the caller of the request from the scope, without a
/// route passing it down. The generated server puts this middleware outside
/// every other, so the authentication middleware below records the caller
/// in a scope that already exists, and every query of the route finds it.
///
/// The scope gets the identifier and the client address the engine gave
/// the request, and the `User-Agent` of the client cut to 256 characters.
/// The engine sends the identifier back in the `x-request-id` header of
/// the response. Behind proxies, the connection comes from the last proxy
/// and the client's address is in `X-Forwarded-For`, whose first entries
/// the client writes itself: with `TRUSTED_PROXY_HOPS` set to the number
/// of proxies in front, the address is the entry that many places from
/// the end, and anything before it is ignored as possibly forged. Without
/// the variable, or with fewer entries than hops, the address of the
/// connection is kept.
///
/// The request also runs inside a [TraceContext], whose trace and span
/// identifiers the log writes on each of its lines, the one the engine
/// opened for it. Behind trusted proxies, those `TRUSTED_PROXY_HOPS`
/// declares, the trace of an incoming `traceparent` goes on, with its
/// `tracestate`, and an incoming
/// `x-request-id` of at most 64 letters, digits, `-`, `_`, `.` or `:`
/// becomes the identifier of the request, so that the log of the proxy and
/// the log of the server name the request the same way. Anything else, or
/// any of them sent straight to the server, which a client writes as it
/// likes, is ignored: the request gets a new identifier and a new trace.
/// The variable is read once, when the middleware is built, from the open
/// [Environment]; the engine reads the same one for the identifier and the
/// address. A request built in memory, as in a test, gets a new identifier
/// ([Identifier.next]) and no address.
///
/// A handler that throws is answered 500 here, inside the scope, so the
/// failure is logged masked with the identifier of the request, which the
/// 500 sends back like any other response (`failedRequest`). A [Refusal]
/// a middleware throws, such as the 413 of a body over
/// [Request.defaultMaxBodyBytes] it read, answers its own status, as it
/// does from a route.
///
/// Throws an [ArgumentError] when `TRUSTED_PROXY_HOPS` is negative.
///
/// ```dart
/// final pipeline = const Pipeline().addMiddleware(requestScope());
/// ```
Middleware requestScope() {
  final hops = Environment.lookup<int>('TRUSTED_PROXY_HOPS') ?? 0;
  if (hops < 0) {
    throw ArgumentError.value(hops, 'TRUSTED_PROXY_HOPS', 'must be 0 or more');
  }
  final isTrusted = hops > 0;
  return (handler) => (context) {
    final headers = context.request.headers;
    final agent = headers['user-agent'];
    final span = engineTraceOf(context.request);
    final trace = span != null
        ? TraceContext.of(span)
        : (isTrusted ? TraceContext.continuing(headers['traceparent'], headers['tracestate']) : null) ??
              TraceContext.start();
    final identity = engineIdentityOf(context.request);
    final scope = RequestScope(
      requestId: identity?.requestId ?? Identifier.next(),
      ip: identity?.clientIp,
      userAgent: agent == null || agent.length <= 256 ? agent : agent.substring(0, 256),
    );
    return TraceContext.run(
      trace,
      () => RequestScope.run(scope, () async {
        try {
          return await handler(context);
        } on WebSocketAccepted {
          rethrow;
        } on Refusal catch (refusal) {
          return Failure(refusal).toResponse();
        } on Object catch (error, stackTrace) {
          return failedRequest(context.request, error, stackTrace);
        }
      }),
    );
  };
}
