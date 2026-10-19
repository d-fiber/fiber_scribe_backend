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

/// A middleware that writes one line per request: when it arrived, how
/// long it took, its method, path and status.
///
/// The lines go to the log of scribe by default, as lines of
/// `Logger('http:access')`: `request answered` at the info level, with the
/// `method`, the `path`, the `status` and the `duration_ms`, and `request
/// failed` at the error level, with the error and its stack, for a
/// request whose handler threw. They are JSON in production like every
/// other line, so a platform that reads the log as JSON reads them too,
/// and they carry the identifier of the request and its trace when the
/// middleware runs inside `requestScope()`. With [logger], they go to it
/// instead as lines of text ([_Access.textLine]), with `true` as second
/// argument for a request whose handler threw.
///
/// A query often carries a secret a client cannot put in a header, the
/// token of a WebSocket a browser opens say, so the value of every pair
/// whose name gives a secret away is masked before the line is written
/// (`Redaction.redactText`), and the text of an error with it: a log is
/// read by more people than the secrets it would hold. The rest of the
/// line is kept, so it still says which request it was. A WebSocket
/// upgrade, which ends the request by taking over its connection, writes
/// no line.
///
/// ```dart
/// Handler middleware(Handler handler) => handler.use(requestLogger());
/// // {"severity":"INFO","scope":"http:access","message":"request answered",
/// //  "method":"GET","path":"/live?token=[redacted]","status":200,...}
/// ```
Middleware requestLogger({
  // ignore: avoid_positional_boolean_parameters
  void Function(String message, bool isError)? logger,
}) {
  final record = logger == null
      ? _logAccess
      : (_Access access) => logger(access.textLine, access.error != null);
  return (handler) => (context) async {
    final startTime = DateTime.now();
    final watch = Stopwatch()..start();
    final method = context.request._source.method;
    final Response response;
    try {
      response = await handler(context);
    } on WebSocketAccepted {
      rethrow;
    } on Object catch (error, stack) {
      record(
        _Access(
          startTime,
          watch.elapsed,
          method,
          context.request.uri,
          error: error,
          stackTrace: stack,
        ),
      );
      rethrow;
    }
    record(
      _Access(
        startTime,
        watch.elapsed,
        method,
        context.request.uri,
        status: response.statusCode,
      ),
    );
    return response;
  };
}

/// One request as [requestLogger] records it: answered with [status], or
/// failed with [error].
final class _Access {
  /// The request of [method] for [uri] that arrived at [startTime] and was
  /// done [elapsed] later.
  const _Access(
    this.startTime,
    this.elapsed,
    this.method,
    this.uri, {
    this.status,
    this.error,
    this.stackTrace,
  });

  /// When the request arrived, on the clock of the machine.
  final DateTime startTime;

  /// How long the handler took to answer or to fail.
  final Duration elapsed;

  /// The method of the request, as the client sent it.
  final String method;

  /// The address the client requested, query included.
  final Uri uri;

  /// The status of the response, or null when the handler threw.
  final int? status;

  /// What the handler threw, or null when it answered.
  final Object? error;

  /// Where the handler threw [error], or null when it answered.
  final StackTrace? stackTrace;

  /// The path of [uri], then its query, if any, with its secrets masked.
  String get path {
    final query = uri.query;
    if (query.isEmpty) return uri.path;
    return '${uri.path}?${Redaction.redactText(query)}';
  }

  /// This request as a line of text, masked: the arrival, the time taken
  /// padded to 15 characters, the method padded to 7, the status in
  /// brackets and [path], or, for a failure, the arrival, the time, the
  /// method and [path] separated by tabs, then the error and its stack.
  String get textLine {
    if (error != null) {
      return Redaction.redactText(
        '$startTime\t$elapsed\t$method\t$path\n$error\n$stackTrace',
      );
    }
    return '${startTime.toIso8601String()} '
        '${elapsed.toString().padLeft(15)} '
        '${method.padRight(7)} [$status] $path';
  }
}

/// Writes [access] as a line of [_accessLog]: an info line for an answer,
/// an error line, with the error and its stack, for a failure.
void _logAccess(_Access access) {
  final fields = {
    'method': access.method,
    'path': access.path,
    'status': ?access.status,
    'duration_ms': access.elapsed.inMicroseconds / 1000,
  };
  if (access.error case final error?) {
    _accessLog.error(
      'request failed',
      fields: fields,
      error: error,
      stackTrace: access.stackTrace,
    );
  } else {
    _accessLog.info('request answered', fields: fields);
  }
}

/// The log of the requests [requestLogger] records.
const _accessLog = Logger('http:access');
