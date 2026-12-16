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
/// instead as lines of text, with `true` as second
/// argument for a request whose handler threw.
///
/// A query often carries a secret a client cannot put in a header, the
/// token of a WebSocket a browser opens say, so the value of every pair
/// whose name gives a secret away is masked before the line is written
/// (`Redaction.redactText`), and the text of an error with it: a log is
/// read by more people than the secrets it would hold. The kit of the
/// engine writes the line ([accessEntry]), so every host reads the same. The rest of the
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
  return (handler) => (context) async {
    final startTime = DateTime.now();
    final watch = Stopwatch()..start();
    final method = context.request._source.method;
    final uri = context.request.uri;
    final Response response;
    try {
      response = await handler(context);
    } on WebSocketAccepted {
      rethrow;
    } on Object catch (error, stack) {
      final entry = accessEntry(
        startTime: startTime,
        elapsed: watch.elapsed,
        method: method,
        path: uri.path,
        query: uri.query,
        error: '$error',
        stackTrace: '$stack',
      );
      _record(entry, logger, method: method, error: error, stackTrace: stack);
      rethrow;
    }
    final entry = accessEntry(
      startTime: startTime,
      elapsed: watch.elapsed,
      method: method,
      path: uri.path,
      query: uri.query,
      status: response.statusCode,
    );
    _record(entry, logger, method: method, status: response.statusCode);
    return response;
  };
}

/// Writes [entry], a request of [method], through [logger], as its line
/// of text, or as a line of [_accessLog]: an info line for an answer with
/// its [status], an error line with the [error] and its [stackTrace] for a
/// failure.
void _record(
  AccessEntry entry,
  // ignore: avoid_positional_boolean_parameters
  void Function(String message, bool isError)? logger, {
  required String method,
  int? status,
  Object? error,
  StackTrace? stackTrace,
}) {
  if (logger != null) {
    logger(entry.line, entry.isFailure);
    return;
  }
  final fields = {
    'method': method,
    'path': entry.path,
    'status': ?status,
    'duration_ms': entry.durationMs,
  };
  if (entry.isFailure) {
    _accessLog.error(entry.message, fields: fields, error: error, stackTrace: stackTrace);
  } else {
    _accessLog.info(entry.message, fields: fields);
  }
}

/// The log of the requests [requestLogger] records.
const _accessLog = Logger('http:access');
