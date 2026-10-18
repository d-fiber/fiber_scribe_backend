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

import 'package:meta/meta.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/refusal.dart';
import 'package:scribe/src/types/scope/request_scope.dart';
import 'package:shelf/shelf.dart' show HijackException;

/// A middleware that answers 503 to a request the routes below it have
/// not answered within [after] of its arrival, thirty seconds unless
/// given.
///
/// A route that waits on a service that hangs, a query on a locked row or
/// a provider that never answers, would otherwise hold its connection, its
/// memory and the patience of its client for as long as the service
/// likes, and a few hundred such requests exhaust a server that is
/// otherwise idle. With a deadline, the client gets a refusal it can retry
/// (`{"error":{"kind":"unavailable",...}}`), the connection is freed, and
/// the request is logged with its path, so the slow route shows up.
///
/// The deadline bounds the time until the routes return their response,
/// not the time to send it: a streamed body, a file or server-sent
/// events, flows for as long as it lasts, and a WebSocket upgrade ends
/// the handling when it takes over its connection. The work of a route
/// that passed its deadline is not stopped, since Dart cannot stop a
/// future from outside and abandoning it halfway would leave a pooled
/// connection or a transaction behind; its response, when it comes, is
/// dropped with its body stream cancelled, and a failure it throws is
/// logged. Until then the request keeps its place under the cap of
/// concurrent requests of `serve` ([holdRequestSlot]), so routes that
/// hang on a service never pile up past it. The services a route waits
/// on keep their own timeouts.
///
/// The time counts from the arrival of the request, reading its body
/// included. A route of `Endpoints` sets its own with `Endpoint.deadline`,
/// and one that does not is given at least its `bodyTimeout`, so a route
/// that waits minutes for a large upload is not cut at thirty seconds. A late request is answered at most
/// a tenth of a second after its deadline, the tick of the one timer all
/// requests of an isolate share.
///
/// The outermost [requestDeadline] starts the clock; one placed further
/// in, in the `_middleware.dart` of a folder whose routes upload files or
/// build reports say, moves the same deadline to [after] from the arrival
/// of the request, longer or shorter, for every route of the folder and
/// of the folders below it.
///
/// Throws an [ArgumentError] when [after] is not positive.
///
/// ```dart
/// // The server: thirty seconds for every route.
/// const Pipeline().addMiddleware(requestDeadline());
///
/// // routes/uploads/_middleware.dart: five minutes for these routes.
/// Handler middleware(Handler handler) =>
///     handler.use(requestDeadline(after: const Duration(minutes: 5)));
/// ```
Middleware requestDeadline({Duration after = defaultRequestDeadline}) {
  if (after <= Duration.zero) {
    throw ArgumentError.value(after, 'after', 'must be positive');
  }
  return (handler) => (context) {
    if (Zone.current[_deadlineKey] case final _Deadline outer) {
      outer.after = after;
      return handler(context);
    }
    return _Deadline(after, context.request).race(() => handler(context));
  };
}

/// Fits the deadline of the request being served to the route that
/// answers it: [after] from its arrival when the route sets one, and
/// otherwise at least [atLeast], the time the route gives its body to
/// arrive.
///
/// `Endpoints` calls it before the route reads anything, with
/// `Endpoint.deadline` and `Endpoint.bodyTimeout`, so a route that waits
/// five minutes for an upload is not answered 503 at thirty seconds, and a
/// route that knows it must answer fast says so without a folder
/// middleware. Outside a [requestDeadline], it does nothing.
///
/// ```dart
/// fitRequestDeadline(null, atLeast: const Duration(minutes: 5));
/// ```
@internal
void fitRequestDeadline(Duration? after, {required Duration atLeast}) {
  if (Zone.current[_deadlineKey] case final _Deadline deadline) {
    if (after != null) {
      deadline.after = after;
    } else if (deadline.after < atLeast) {
      deadline.after = atLeast;
    }
  }
}

/// The deadline [requestDeadline] gives a request when it is given none,
/// thirty seconds.
///
/// It matches [Request.defaultBodyTimeout], so a route that reads its
/// body slowly meets one limit or the other at the same time, and stays
/// under the minute after which nginx and the load balancers of AWS give
/// up by default, so the client reads scribe's refusal rather than theirs.
const defaultRequestDeadline = Duration(seconds: 30);

/// The key under which the zone of a request holds its [_Deadline].
final _deadlineKey = Object();

/// The log of the requests that passed their deadline.
const _deadlineLog = Logger('http');

/// The deadline of one request: when it arrived, and the moment after
/// which [_watch] answers it 503.
///
/// A [requestDeadline] further in finds it in the zone the handler runs
/// in and moves it, so one request has one deadline whatever the number
/// of middlewares that set one.
final class _Deadline {
  /// The deadline of [_request], [after] from now.
  _Deadline(this.after, this._request) : _arrival = _watch.now;

  /// The zone the request is handled in, whose [RequestScope] gives the
  /// log of [expire] the identifier of the request.
  final Zone _zone = Zone.current;

  /// When the request arrived, in microseconds of [_watch].
  final int _arrival;

  /// How long after its arrival the request is answered 503.
  ///
  /// A [requestDeadline] further in sets it; the next tick of [_watch]
  /// answers the request when that time has already passed.
  Duration after;

  /// The request this deadline bounds, whose path the log names.
  final Request _request;

  /// The answer the client gets: the response of the handler, or the 503.
  final _answer = Completer<Response>();

  /// The release of the place the request keeps under the cap of `serve`
  /// once it is answered 503, called when the handler settles; null before
  /// the 503.
  void Function()? _release;

  /// When the request is answered 503, in microseconds of [_watch].
  int get due => _arrival + after.inMicroseconds;

  /// Runs [handle] in a zone that holds this deadline, and gives what it
  /// returns, or a 503 once the deadline passed.
  ///
  /// A response that comes after the 503 has its body stream cancelled,
  /// so a file it opened is closed, and a failure that comes after it is
  /// logged with the path of the request. A failure before the deadline,
  /// the [HijackException] of a WebSocket upgrade included, is passed on
  /// as it is.
  Future<Response> race(FutureOr<Response> Function() handle) {
    _watch.add(this);
    runZoned(
      () => Future.sync(handle),
      zoneValues: {_deadlineKey: this},
    ).then(_settle, onError: _fail);
    return _answer.future;
  }

  /// Answers the request 503, unless it was answered already, and logs it
  /// in the zone of the request.
  void expire() => _zone.run(_expire);

  /// The work of [expire], in the zone of the request.
  void _expire() {
    if (_answer.isCompleted) return;
    _release = holdRequestSlot();
    _deadlineLog.warning(
      'a request passed its deadline, answered 503',
      fields: {
        'path': _request.uri.path,
        'deadline_ms': after.inMilliseconds,
      },
    );
    _answer.complete(_late.toResponse());
  }

  /// Hands [response] to the client, or drops it when the 503 went first.
  void _settle(Response response) {
    _watch.remove(this);
    if (!_answer.isCompleted) return _answer.complete(response);
    _release?.call();
    response.bytes().listen(null).cancel().ignore();
  }

  /// Passes [error] on to the server, or logs it when the 503 went first.
  void _fail(Object error, StackTrace stackTrace) {
    _watch.remove(this);
    if (!_answer.isCompleted) return _answer.completeError(error, stackTrace);
    _release?.call();
    if (error is HijackException) return;
    _deadlineLog.error(
      'a handler failed after its deadline',
      fields: {'path': _request.uri.path},
      error: error,
      stackTrace: stackTrace,
    );
  }
}

/// The watch of the isolate, which answers every request past its
/// deadline.
final _watch = _DeadlineWatch();

/// The one clock and the one timer that every [_Deadline] of an isolate
/// shares.
///
/// A timer per request cost 2.1 µs to start and cancel, most of what a
/// deadline costs, for a request that nearly always answers in time. One
/// timer that ticks every [tick] while a request is in flight, and looks
/// at each one, costs a set insertion and removal per request instead,
/// and answers a late request at most [tick] after its deadline, which
/// is nothing next to a deadline of seconds.
final class _DeadlineWatch {
  /// How often the requests in flight are looked at, a tenth of a second.
  static const tick = Duration(milliseconds: 100);

  /// The time since this isolate first needed a deadline.
  final _clock = Stopwatch()..start();

  /// The deadlines of the requests in flight.
  final _pending = <_Deadline>{};

  /// The timer that ticks while [_pending] is not empty, in the root zone
  /// rather than in the zone of the request that started it.
  Timer? _timer;

  /// The current time, in microseconds of [_clock].
  int get now => _clock.elapsedMicroseconds;

  /// Watches [deadline] until it is [remove]d or it passes.
  void add(_Deadline deadline) {
    _pending.add(deadline);
    _timer ??= Zone.root.createPeriodicTimer(tick, (_) => _sweep());
  }

  /// Stops watching [deadline], whose request was answered.
  void remove(_Deadline deadline) => _pending.remove(deadline);

  /// Answers each deadline that passed, and stops the timer when no
  /// request is left in flight.
  void _sweep() {
    final current = now;
    final passed = [
      for (final deadline in _pending)
        if (deadline.due <= current) deadline,
    ];
    _pending.removeAll(passed);
    for (final deadline in passed) {
      deadline.expire();
    }
    if (_pending.isEmpty) {
      _timer?.cancel();
      _timer = null;
    }
  }
}

/// The refusal of a request that passed its deadline.
const _late = Failure(
  Refusal.unavailable('This request took too long to answer.'),
);
