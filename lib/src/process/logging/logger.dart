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

import 'dart:io';

import 'package:engine/kit.dart' show logLine;

import '../../types/errors/programming_error.dart';
import '../../types/scope/request_scope.dart';
import '../../types/values/clock.dart';
import '../config/environment.dart';
import 'redaction.dart';
import 'trace_context.dart';

/// How serious a log line is, named as Cloud Logging reads it.
enum LogLevel {
  /// Detail only useful while debugging.
  debug('DEBUG'),

  /// Something normal happened.
  info('INFO'),

  /// Something unexpected happened, and the server coped.
  warning('WARNING'),

  /// Something failed, and a human may have to look.
  error('ERROR'),

  /// The server cannot do its job.
  critical('CRITICAL');

  /// A level written as [severity].
  const LogLevel(this.severity);

  /// The value written in the `severity` field of a JSON line.
  final String severity;

  /// The level named [name], in any case, or `null` when none is.
  static LogLevel? named(String name) => values.asNameMap()[name.toLowerCase()];
}

/// How a log line is written: one JSON object per line for Cloud Logging,
/// or a line for a terminal. `engine_kit` writes both
/// (`engine_kit::process::logging::line`), so the fields, their order,
/// the masking of secrets and the form of an instant or a duration are the
/// same whatever writes the line.
enum LogFormat {
  /// One JSON object per line, as Cloud Logging reads it.
  json,

  /// `SEVERITY [scope] message key=value`, for a terminal.
  text;

  /// The format named [name], in any case, or `null` when none is.
  static LogFormat? named(String name) => values.asNameMap()[name.toLowerCase()];
}

/// Where finished log lines go.
typedef LogSink = void Function(String line);

/// A logger for one scope, such as `auth:sign-in` or `queue:emails`.
///
/// Every line goes to standard output, which Docker, Cloud Logging and
/// CloudWatch all collect, so changing target never changes logging. Values
/// go in `fields`, never inside the message, so that they can be searched.
/// Fields whose name gives away a secret are masked before writing, and the
/// request identifier of the current request is added on its own, with the
/// trace and span identifiers of its [TraceContext].
///
/// ```dart
/// const log = Logger('auth:sign-in');
/// log.info('session issued', fields: {'account_id': id});
/// ```
final class Logger {
  /// A logger whose lines carry [scope].
  const Logger(this.scope);

  /// The package and subject this logger writes for, in lower case.
  final String scope;

  /// The lowest level written, `info` until [configure] changes it.
  static LogLevel _minimum = LogLevel.info;

  /// The format of every line, JSON until [configure] changes it.
  static LogFormat _format = LogFormat.json;

  /// Where every line goes, standard output until [configure] changes it.
  static LogSink _sink = stdout.writeln;

  /// Sets the lowest level written, the line format and where lines go.
  ///
  /// The generated server sets the first two at start-up through
  /// [configureFrom]; a test passes a [sink] that collects lines.
  ///
  /// ```dart
  /// Logger.configure(sink: recorder.call, minimum: LogLevel.debug);
  /// ```
  static void configure({
    LogLevel? minimum,
    LogFormat? format,
    LogSink? sink,
  }) {
    if (minimum != null) _minimum = minimum;
    if (format != null) _format = format;
    if (sink != null) _sink = sink;
  }

  /// Sets the lowest level and the format from `LOG_LEVEL` and `LOG_FORMAT`.
  ///
  /// `LOG_LEVEL` names a [LogLevel] and defaults to `info`; `LOG_FORMAT` is
  /// `json` or `text` and defaults to `json`. Any other value stops the
  /// start-up with a [ConfigurationError]. The generated server calls it in
  /// each isolate before it opens any service, so the first line it writes
  /// already has the level and the format of the environment.
  static void configureFrom(Environment environment) {
    final level = environment.get<String>('LOG_LEVEL', fallback: 'info');
    final format = environment.get<String>('LOG_FORMAT', fallback: 'json');
    configure(
      minimum:
          LogLevel.named(level) ??
          (throw ConfigurationError.invalid(
            'LOG_LEVEL',
            'one of ${LogLevel.values.map((l) => l.name).join(', ')}',
          )),
      format: LogFormat.named(format) ?? (throw ConfigurationError.invalid('LOG_FORMAT', 'json or text')),
    );
  }

  /// Puts back the defaults: `info`, JSON, standard output.
  static void reset() {
    _minimum = LogLevel.info;
    _format = LogFormat.json;
    _sink = stdout.writeln;
  }

  /// Whether a line at [level] would be written.
  ///
  /// A caller whose fields cost something to build checks this first, so
  /// that a filtered line costs nothing.
  static bool isEnabled(LogLevel level) => level.index >= _minimum.index;

  /// Writes a [LogLevel.debug] line.
  void debug(String message, {Map<String, Object?> fields = const {}}) => log(LogLevel.debug, message, fields: fields);

  /// Writes a [LogLevel.info] line.
  void info(String message, {Map<String, Object?> fields = const {}}) => log(LogLevel.info, message, fields: fields);

  /// Writes a [LogLevel.warning] line.
  void warning(String message, {Map<String, Object?> fields = const {}}) =>
      log(LogLevel.warning, message, fields: fields);

  /// Writes a [LogLevel.error] line, with the [error] and its [stackTrace].
  void error(
    String message, {
    Map<String, Object?> fields = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    LogLevel.error,
    message,
    fields: fields,
    error: error,
    stackTrace: stackTrace,
  );

  /// Writes a [LogLevel.critical] line, with the [error] and its [stackTrace].
  void critical(
    String message, {
    Map<String, Object?> fields = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    LogLevel.critical,
    message,
    fields: fields,
    error: error,
    stackTrace: stackTrace,
  );

  /// Writes a line at [level], unless it is below the configured minimum.
  ///
  /// The line's own keys (`severity`, `time`, `scope`, `message`,
  /// `request_id`, `trace_id`, `span_id`, `error`, `stack_trace`) always
  /// hold what the logger wrote: a field that takes one of these names is
  /// written as `field_<name>`. The kit masks the fields and the text of
  /// [error], since an error often quotes the URL or the header it failed
  /// on, and writes an instant or a duration in one format. An error, a
  /// trace or a field value whose `toString` throws is written as its type,
  /// so a line never throws whatever the caller hands it.
  ///
  /// ```dart
  /// log.log(LogLevel.info, 'retried', fields: {'request_id': 'x'});
  /// // {..., "request_id": "<the scope's>", "field_request_id": "x"}
  /// ```
  void log(
    LogLevel level,
    String message, {
    Map<String, Object?> fields = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!isEnabled(level)) return;
    final trace = TraceContext.current;
    _sink(
      logLine(
        json: _format == LogFormat.json,
        severity: level.severity,
        time: Clock.now(),
        scope: scope,
        message: message,
        requestId: RequestScope.current?.requestId,
        traceId: trace?.traceId,
        spanId: trace?.spanId,
        fields: fields,
        error: error == null ? null : Redaction.textOf(error),
        stackTrace: stackTrace == null ? null : Redaction.textOf(stackTrace),
      ),
    );
  }
}
