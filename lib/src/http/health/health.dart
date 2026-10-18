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

import 'package:scribe/src/http/health/health_check.dart';
import 'package:scribe/src/http/messages/method.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The path under which scribe answers its health probes, which no route of
/// a project answers.
const healthPath = '/_health';

/// The path of the liveness probe, which answers 200 while the process
/// serves.
const livePath = '$healthPath/live';

/// The path of the readiness probe, which answers 200 when every service
/// the server needs answers, and 503 otherwise.
const readyPath = '$healthPath/ready';

/// [project], with the liveness and readiness probes answered in front of
/// it, and every other path under [healthPath] answered 404.
///
/// A platform asks two questions of each instance. Liveness asks whether
/// the process still serves: when it stops answering, the platform
/// restarts the instance. Readiness asks whether it can serve now: when it
/// cannot, the load balancer sends its traffic elsewhere until it can,
/// without a restart that would not bring a database back. Answering both
/// with the same probe either restarts every instance during an outage of
/// Postgres, or keeps sending traffic to an instance that can only answer
/// 500.
///
/// `GET` or `HEAD` on [livePath] answers 200 `{"status":"live"}` without
/// any work. On [readyPath], it runs every check of [checks], by default
/// [HealthCheck.database] and [HealthCheck.valkey], together, within
/// [readinessDeadline], and answers 200 `{"status":"ready"}` when all pass
/// and 503 `{"status":"unavailable"}` otherwise. Another method answers
/// 405. Neither body names a service, an address or an error, since
/// the probes answer anyone who reaches the server: what failed goes to
/// the log, at `warning` when the server stops being ready, with the name
/// of each failed check and its masked error, and at `info` when it is
/// ready again. A probe that changes nothing writes no line, so a probe
/// every second does not fill the log.
///
/// The probes need no token: an AWS load balancer cannot send a header with
/// its health check, and what they answer tells nothing an attacker could
/// use. Their cost is bounded instead: the answer of a readiness check is
/// kept for [readinessKept], and probes that arrive while a check runs wait
/// for it, so a flood of probes costs each service one call per second per
/// isolate. Each isolate of a production server answers for its own pools,
/// which are the ones the request that follows would use.
///
/// The probes answer outside the scope of a request and outside every
/// middleware, so no authentication refuses them and no access log writes
/// them; the paths are compared as [Router] compares them.
///
/// ```dart
/// final handler = withHealth(routes);
/// // GET /_health/ready answers 200 {"status":"ready"} when Postgres
/// // and Valkey answer, 503 {"status":"unavailable"} otherwise
/// ```
Handler withHealth(Handler project, {List<HealthCheck>? checks}) {
  final readiness = _Readiness(
    checks ?? [HealthCheck.database, HealthCheck.valkey],
  );
  return (context) {
    final path = context.request.uri.path;
    if (path != healthPath && !path.startsWith('$healthPath/')) {
      return project(context);
    }
    if (path != livePath && path != readyPath) return _notFound;
    if (!_reads(context.request)) return _notAllowed;
    return path == livePath ? _live() : readiness.answer();
  };
}

/// The longest a readiness probe waits for its checks, two seconds, under
/// the timeout of the probes of Kubernetes, Cloud Run and an AWS load
/// balancer, so a check that hangs answers 503 rather than a timeout.
const readinessDeadline = Duration(seconds: 2);

/// How long the answer of a readiness probe is kept, one second.
const readinessKept = Duration(seconds: 1);

/// The answer to a request under [healthPath] that is not a probe.
final _notFound = sharedResponse(HttpStatus.notFound, 'Not Found');

/// The answer to a probe sent with a method other than `GET` or `HEAD`.
final _notAllowed = sharedResponse(
  HttpStatus.methodNotAllowed,
  'Method Not Allowed',
);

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

/// The answer of the liveness probe.
Response _live() => _probeAnswer(HttpStatus.ok, 'live');

/// A probe answer of [status] whose body is `{"status": <word>}`, never
/// kept by a cache between the platform and the server.
Response _probeAnswer(int status, String word) => Response.json(
  statusCode: status,
  body: {'status': word},
  headers: {HttpHeaders.cacheControlHeader: 'no-store'},
);

/// The readiness of one isolate: its last answer, kept for
/// [readinessKept], and the check in flight that probes wait for.
final class _Readiness {
  /// The readiness of the services [_checks] name, with no answer yet.
  _Readiness(this._checks);

  /// The checks every probe runs.
  final List<HealthCheck> _checks;

  /// How long ago [_kept] was answered, started on the first answer.
  final Stopwatch _age = Stopwatch();

  /// Whether the last check passed, null before the first.
  bool? _kept;

  /// The check in flight, which every probe that arrives meanwhile waits
  /// for.
  Future<bool>? _running;

  /// The answer of a readiness probe: the one kept when it is fresh, the
  /// one of the check in flight, or that of a new check.
  Future<Response> answer() async {
    final kept = _kept;
    final ready = kept != null && _age.elapsed < readinessKept
        ? kept
        : await (_running ??= _check().whenComplete(() => _running = null));
    return ready
        ? _probeAnswer(HttpStatus.ok, 'ready')
        : _probeAnswer(HttpStatus.serviceUnavailable, 'unavailable');
  }

  /// Runs every check together within [readinessDeadline], keeps whether
  /// all passed, and logs when that changes.
  Future<bool> _check() async {
    final failures = <String, String>{};
    await Future.wait([
      for (final check in _checks)
        _passes(check).then((failure) {
          if (failure != null) failures[check.name] = failure;
        }),
    ]);
    final ready = failures.isEmpty;
    if (ready && _kept == false) {
      _log.info('ready again');
    } else if (!ready && (_kept ?? true)) {
      _log.warning('not ready', fields: failures);
    }
    _kept = ready;
    _age
      ..reset()
      ..start();
    return ready;
  }

  /// Null when [check] answers within [readinessDeadline], the text of
  /// its failure otherwise.
  static Future<String?> _passes(HealthCheck check) async {
    try {
      await check.probe().timeout(readinessDeadline);
      return null;
    } on TimeoutException {
      return 'no answer within ${readinessDeadline.inSeconds} seconds';
    } on Object catch (error) {
      return '$error';
    }
  }
}

/// The log of the probes, whose lines carry the scope `health`.
const _log = Logger('health');
