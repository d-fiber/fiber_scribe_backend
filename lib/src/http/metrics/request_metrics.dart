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

import 'package:scribe/src/http/messages/method.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/process/metrics/metrics.dart';
import 'package:shelf/shelf.dart' show HijackException;

/// The middleware that counts each request and measures its duration, by
/// method, route and status class, in the [Metrics] of its isolate.
///
/// The rate of requests, the share that fail and the time they take, route
/// by route, are the first numbers anyone reads when a server misbehaves,
/// and the ones an alert watches. The middleware records three metrics:
///
/// | Metric | Kind | Labels |
/// | --- | --- | --- |
/// | `scribe_http_requests_total` | counter | `method`, `route`, `status` |
/// | `scribe_http_request_duration_seconds` | histogram | `method`, `route` |
/// | `scribe_http_requests_in_flight` | gauge | none |
///
/// `status` is the class of the status, `2xx` to `5xx`, and `1xx` for a
/// WebSocket that took over its connection; a handler that throws counts
/// as `5xx`. `method` is one of [HttpMethod], or `other`. `route` is the
/// pattern of the route that answered, mount prefixes included, such as
/// `/todos/<id>`, which every [Router] the request passes through writes
/// into a [MatchedRoute] the middleware opens around the handler. A
/// request no router matched is `unmatched`, whatever its status: a file
/// of `public/`, a 401 or a 429 a middleware gave before the routes, a 403
/// of `cors()`, as well as a 404 or a 405, which a router matching a path
/// but not a method gives. A label drawn from the path would let a client
/// fill the [maxRouteLabels] labels with paths of its own before routing,
/// and a raw path would make one series per identifier it sends, a series
/// being kept for the life of the isolate.
///
/// The generated server puts it outside `requestScope()`, so the 500 that
/// scope answers for a handler that throws is counted with its status.
///
/// ```dart
/// final pipeline = const Pipeline()
///     .addMiddleware(requestMetrics())
///     .addMiddleware(requestScope());
/// ```
Middleware requestMetrics() {
  final requests = Metrics.counter(
    'scribe_http_requests_total',
    help: 'Requests answered, by method, route and status class.',
    labels: ['method', 'route', 'status'],
  );
  final durations = Metrics.histogram(
    'scribe_http_request_duration_seconds',
    help: 'Time to answer a request, in seconds, by method and route.',
    labels: ['method', 'route'],
  );
  final inFlight = Metrics.gauge(
    'scribe_http_requests_in_flight',
    help: 'Requests being answered.',
  );
  final routes = _RouteLabels();
  return (handler) => (context) async {
    final watch = Stopwatch()..start();
    final matched = MatchedRoute();
    inFlight.add(1);
    var status = 500;
    try {
      final response = await matched.recordIn(() => handler(context));
      status = response.statusCode;
      return response;
    } on HijackException {
      status = 101;
      rethrow;
    } finally {
      inFlight.add(-1);
      final method = _methodLabel(context.request);
      final route = routes.of(status, matched);
      requests.add([method, route, '${status ~/ 100}xx']);
      durations.observe(watch.elapsedMicroseconds / 1e6, [method, route]);
    }
  };
}

/// The most route labels a server keeps, 200, past which a new one is
/// written `other`.
const maxRouteLabels = 200;

/// The label of the method of [request], `other` for a method outside
/// [HttpMethod], which reading it refuses.
String _methodLabel(Request request) {
  try {
    return request.method.value;
  } on Exception {
    return 'other';
  }
}

/// The route labels a server has given, at most [maxRouteLabels].
final class _RouteLabels {
  /// The labels given so far.
  final Set<String> _given = {};

  /// The label of a request answered with [status]: the pattern [matched]
  /// recorded, `unmatched` when no router matched or for a 404 or a 405,
  /// and `other` once [maxRouteLabels] labels were given and this one is
  /// new.
  ///
  /// A 404 or a 405 is `unmatched` even under a pattern: a mounted router
  /// that matched its prefix and no route answers 404, and a route that
  /// answers 404 for a missing row is counted there too.
  String of(int status, MatchedRoute matched) {
    final label = status == 404 || status == 405
        ? 'unmatched'
        : matched.pattern ?? 'unmatched';
    if (_given.contains(label)) return label;
    if (_given.length >= maxRouteLabels) return 'other';
    _given.add(label);
    return label;
  }
}
