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

import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/process/logging/trace_context.dart';
import 'package:scribe/src/types/errors/refusal.dart';
import 'package:scribe/src/types/scope/request_scope.dart';
import 'package:scribe/src/types/values/identifier.dart';
import 'package:shelf/shelf.dart' show HijackException;

/// The middleware that runs each request inside its own [RequestScope].
///
/// The owner filter of the tables, the row-level security of Postgres and
/// the access log read the caller of the request from the scope, without a
/// route passing it down. The generated server puts this middleware outside
/// every other, so the authentication middleware below records the caller
/// in a scope that already exists, and every query of the route finds it.
///
/// The scope gets an identifier, sent back in the `x-request-id` header
/// of the response, the `User-Agent` of the client cut to 256 characters,
/// and the address of the client. Behind proxies, the
/// connection comes from the last proxy and the client's address is in
/// `X-Forwarded-For`, whose first entries the client writes itself: with
/// `TRUSTED_PROXY_HOPS` set to the number of proxies in front, the address
/// is the entry that many places from the end, and anything before it is
/// ignored as possibly forged. Without the variable, or with fewer entries
/// than hops, the address of the connection is kept. The variable is read
/// once, when the middleware is built, from the open [Environment].
///
/// The request also runs inside a [TraceContext], whose trace and span
/// identifiers the log writes on each of its lines. Behind trusted proxies,
/// those `TRUSTED_PROXY_HOPS` declares, the trace of an incoming
/// `traceparent` goes on, with its `tracestate`, and an incoming
/// `x-request-id` of at most [maxForwardedRequestIdLength] letters, digits,
/// `-`, `_`, `.` or `:` becomes the identifier of the request, so that the
/// log of the proxy and the log of the server name the request the same
/// way. Anything else, or any of them sent straight to the server, which a
/// client writes as it likes, is ignored: the request gets a new
/// identifier ([Identifier.next]) and a new trace. A request the engine
/// received (`SCRIBE_ENGINE=1`) takes the identifier and the client
/// address the engine gave it by the same rules ([engineIdentityOf]),
/// since the engine writes its own identifier in `x-request-id`.
///
/// A handler that throws is answered 500 here, inside the scope, so the
/// failure is logged masked with the identifier of the request, which the
/// 500 sends back like any other response (`failedRequest`). A [Refusal]
/// a middleware throws, such as the 413 of a body over
/// [Request.defaultMaxBodyBytes] it read, answers its own status, as it
/// does from a route.
///
/// A body nothing read is read and dropped once the handler answered,
/// within [Request.defaultMaxBodyBytes] and [Request.defaultBodyTimeout]
/// (`discardUnreadBody`): dart:io would otherwise wait for the whole of
/// it before it sends the response, with no bound and no deadline, so a
/// client that sends a body a byte at a time to any route, one that
/// answers 404 included, would hold its connection for as long as it
/// liked. The engine reads and drops such a body itself, within its own
/// bounds, so a request it received is not waited on.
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
  final trusted = hops > 0;
  return (handler) => (context) async {
    final headers = context.request.headers;
    final agent = headers['user-agent'];
    final trace =
        (trusted
            ? TraceContext.continuing(
                headers['traceparent'],
                headers['tracestate'],
              )
            : null) ??
        TraceContext.start();
    final identity = engineIdentityOf(context.request);
    final scope = RequestScope(
      requestId:
          identity?.requestId ??
          (trusted ? forwardedRequestId(headers['x-request-id']) : null) ??
          Identifier.next(),
      ip: identity?.clientIp ?? clientAddress(context.request, hops: hops),
      userAgent: agent == null || agent.length <= 256
          ? agent
          : agent.substring(0, 256),
    );
    final response = await TraceContext.run(
      trace,
      () => RequestScope.run(scope, () async {
        try {
          return await handler(context);
        } on HijackException {
          rethrow;
        } on Refusal catch (refusal) {
          return Failure(refusal).toResponse();
        } on Object catch (error, stackTrace) {
          return failedRequest(context.request, error, stackTrace);
        }
      }),
    );
    if (discardUnreadBody(context.request) case final reading?) {
      await reading;
    }
    return response.copyWith(headers: {'x-request-id': scope.requestId});
  };
}

/// The longest `x-request-id` a trusted proxy may set, 64 characters,
/// room for a UUID, a ULID or the identifier of a load balancer.
const int maxForwardedRequestIdLength = 64;

/// [header], the `x-request-id` a trusted proxy sent, when it is one to
/// keep: 1 to [maxForwardedRequestIdLength] letters, digits, `-`, `_`, `.`
/// or `:`; null otherwise, so the request gets an identifier of its own.
///
/// The identifier goes on every log line and back in a header, so a value
/// with a space, a quote or a control character, which could break a line
/// or a search, is refused whole rather than cleaned.
///
/// ```dart
/// forwardedRequestId('7f3c-41e2'); // 7f3c-41e2
/// forwardedRequestId('a b'); // null
/// ```
String? forwardedRequestId(String? header) {
  if (header == null ||
      header.isEmpty ||
      header.length > maxForwardedRequestIdLength) {
    return null;
  }
  for (final unit in header.codeUnits) {
    final allowed =
        (unit >= 0x30 && unit <= 0x3a) ||
        (unit >= 0x41 && unit <= 0x5a) ||
        (unit >= 0x61 && unit <= 0x7a) ||
        unit == 0x2d ||
        unit == 0x2e ||
        unit == 0x5f;
    if (!allowed) return null;
  }
  return header;
}

/// The address [request] comes from, trusting the last [hops] proxies:
/// the entry of `X-Forwarded-For` [hops] places from the end, or the
/// address of the connection with zero hops or fewer entries.
///
/// Some proxies write the port of the client after its address,
/// `203.0.113.7:51234` or `[2001:db8::7]:443`; the port is dropped, since
/// an address with a port is not one the rate limiter can read: every such
/// client would count in the one bucket of unreadable addresses, where
/// one of them could exhaust the limit of all the others.
///
/// ```dart
/// // X-Forwarded-For: 6.6.6.6, 203.0.113.7, behind one trusted proxy
/// clientAddress(request, hops: 1); // 203.0.113.7
/// ```
String clientAddress(Request request, {required int hops}) {
  if (hops > 0) {
    final entries = [
      for (final entry in (request.headers['x-forwarded-for'] ?? '').split(','))
        if (entry.trim().isNotEmpty) entry.trim(),
    ];
    if (entries.length >= hops) {
      return _withoutPort(entries[entries.length - hops]);
    }
  }
  return request.connectionInfo.remoteAddress.address;
}

/// [entry] of `X-Forwarded-For` without the port a proxy may write after
/// the address: an IPv6 address in brackets loses them, and an entry
/// with a single colon is an IPv4 address and its port, since an IPv6
/// address without brackets holds at least two.
///
/// ```dart
/// _withoutPort('[2001:db8::7]:443'); // 2001:db8::7
/// _withoutPort('203.0.113.7:51234'); // 203.0.113.7
/// _withoutPort('2001:db8::7'); // 2001:db8::7
/// ```
String _withoutPort(String entry) {
  if (entry.startsWith('[')) {
    final end = entry.indexOf(']');
    return end < 0 ? entry : entry.substring(1, end);
  }
  final colon = entry.indexOf(':');
  if (colon < 0 || colon != entry.lastIndexOf(':')) return entry;
  return entry.substring(0, colon);
}
