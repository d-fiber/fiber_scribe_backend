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

import 'dart:async';
import 'dart:io';

import 'package:scribe/src/http/auth/same_secret.dart';
import 'package:scribe/src/http/messages/method.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/process/metrics/metrics_hub.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The path a scraper reads the metrics of the server on, which no route
/// of a project answers.
const metricsPath = '/_metrics';

/// The shortest `METRICS_TOKEN` accepted, 32 characters, so that guessing
/// it is out of reach of any number of tries.
const minMetricsTokenLength = 32;

/// [project], with the metrics of the process answered on [metricsPath]
/// to a scraper that shows `METRICS_TOKEN`, and every other request for
/// that path answered 404.
///
/// The metrics name every route of the server, how much each one serves
/// and how often it fails: a map of the server and of its weak points,
/// which only the people who run it read. A `GET` or `HEAD` on
/// [metricsPath] with `Authorization: Bearer <METRICS_TOKEN>` answers 200
/// with the text format of Prometheus, version 0.0.4, gathered from every
/// isolate of the process ([MetricsHub.gather]). The token is compared in
/// constant time. Without `METRICS_TOKEN`, with another token, without
/// one or with another method, the path answers 404, as a path the server
/// does not serve: a refusal tells a stranger nothing, not even that the
/// metrics exist. When an isolate of the process does not answer in time,
/// the scrape answers 503 rather than a part of the process read as if it
/// were the whole.
///
/// A port of its own for the metrics is not used: Cloud Run exposes one
/// port per container, and a second listener reached by mistake from the
/// internet would have no protection at all. Prometheus, Google Managed
/// Prometheus and the agent of CloudWatch all send a bearer token with
/// their scrape.
///
/// The token is read once, when the handler is built, from the open
/// [Environment]. Throws a [ConfigurationError] when `METRICS_TOKEN` is
/// set and shorter than [minMetricsTokenLength].
///
/// ```dart
/// final handler = withMetrics(routes);
/// // GET /_metrics with Authorization: Bearer <METRICS_TOKEN>
/// // answers scribe_http_requests_total{...} and the other metrics
/// ```
Handler withMetrics(Handler project) {
  final token = Environment.lookup<String>('METRICS_TOKEN');
  if (token != null && token.length < minMetricsTokenLength) {
    throw ConfigurationError.invalid(
      'METRICS_TOKEN',
      'a secret of at least $minMetricsTokenLength characters',
    );
  }
  return (context) {
    final request = context.request;
    if (request.uri.path != metricsPath) return project(context);
    if (token == null || !_reads(request) || !_shows(request, token)) {
      return _notFound;
    }
    return _exposition();
  };
}

/// The answer to a request for [metricsPath] the server refuses, the same
/// whatever the reason.
final _notFound = sharedResponse(HttpStatus.notFound, 'Not Found');

/// The metrics of the process in the text format of Prometheus, or 503
/// when an isolate does not answer in time.
Future<Response> _exposition() async {
  try {
    final snapshot = await MetricsHub.gather();
    return Response(
      body: snapshot.render(),
      headers: {
        HttpHeaders.contentTypeHeader: 'text/plain; version=0.0.4',
        HttpHeaders.cacheControlHeader: 'no-store',
      },
    );
  } on TimeoutException {
    return Response(statusCode: HttpStatus.serviceUnavailable);
  }
}

/// Whether [request] shows [token] as its bearer token.
bool _shows(Request request, String token) {
  final authorization = request.headers['authorization'];
  const scheme = 'bearer ';
  if (authorization == null ||
      authorization.length <= scheme.length ||
      authorization.substring(0, scheme.length).toLowerCase() != scheme) {
    return false;
  }
  return sameSecret(token, authorization.substring(scheme.length));
}

/// Whether [request] was sent with `GET` or `HEAD`; a method outside
/// [HttpMethod], which reading it refuses, is neither.
bool _reads(Request request) {
  try {
    final method = request.method;
    return method == HttpMethod.get || method == HttpMethod.head;
  } on Exception {
    return false;
  }
}
