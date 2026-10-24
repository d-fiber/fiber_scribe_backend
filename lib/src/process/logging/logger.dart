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

import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/process/logging/redaction.dart';
import 'package:scribe/src/process/logging/trace_context.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/scope/request_scope.dart';
import 'package:scribe/src/types/values/clock.dart';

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

/// How a log line is written.
///
/// Each format renders the entry the logger built, so the logger never
/// asks which format it writes.
///
/// ```dart
/// LogFormat.text.render({'severity': 'INFO', 'scope': 'auth', 'message': 'hi'});
/// // INFO [auth] hi
/// ```
enum LogFormat {
  /// One JSON object per line, read as a structured entry by the platforms.
  json(_renderJson),

  /// `[scope] message key=value`, readable in a terminal during development.
  text(_renderText);

  /// A format that writes an entry with [_render].
  const LogFormat(this._render);

  /// How this format writes an entry.
  final String Function(Map<String, Object?> entry) _render;

  /// The format named [name], in any case, or `null` when none is.
  static LogFormat? named(String name) =>
      values.asNameMap()[name.toLowerCase()];

  /// [entry] written as one line in this format.
  String render(Map<String, Object?> entry) => _render(entry);
}

/// [entry] as one line of JSON, a value JSON cannot hold written as its
/// text.
String _renderJson(Map<String, Object?> entry) =>
    jsonEncode(entry, toEncodable: (value) => '$value');

/// [entry] as `SEVERITY [scope] message key=value`, for a terminal.
String _renderText(Map<String, Object?> entry) {
  const leading = {'severity', 'time', 'scope', 'message'};
  final rest = entry.entries
      .where((field) => !leading.contains(field.key))
      .map((field) => '${field.key}=${field.value}')
      .join(' ');
  final line = '${entry['severity']} [${entry['scope']}] ${entry['message']}';
  return rest.isEmpty ? line : '$line $rest';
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
      format:
          LogFormat.named(format) ??
          (throw ConfigurationError.invalid('LOG_FORMAT', 'json or text')),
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
  void debug(String message, {Map<String, Object?> fields = const {}}) =>
      log(LogLevel.debug, message, fields: fields);

  /// Writes a [LogLevel.info] line.
  void info(String message, {Map<String, Object?> fields = const {}}) =>
      log(LogLevel.info, message, fields: fields);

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
  /// hold what the logger wrote: a field that takes one of these names is written as
  /// `field_<name>`. Fields are masked by [Redaction.redact], and the text of
  /// [error] by [Redaction.redactText], since an error often quotes the URL
  /// or the header it failed on. An error, a trace or a field value whose
  /// `toString` throws is written as its type, by [Redaction.textOf], so a
  /// line never throws whatever the caller hands it.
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
    final entry = <String, Object?>{
      'severity': level.severity,
      'time': Clock.now().toIso8601String(),
      'scope': scope,
      'message': message,
      if (RequestScope.current case final scope?) 'request_id': scope.requestId,
      if (TraceContext.current case final trace?) ...{
        'trace_id': trace.traceId,
        'span_id': trace.spanId,
      },
    };
    for (final MapEntry(:key, :value) in Redaction.redact(fields).entries) {
      entry[_fieldKey(key, entry)] = value;
    }
    if (error != null) {
      entry['error'] = Redaction.redactText(Redaction.textOf(error));
    }
    if (stackTrace != null) entry['stack_trace'] = Redaction.textOf(stackTrace);
    _sink(_format.render(entry));
  }

  /// The keys a line writes itself, which no field may take.
  static const Set<String> _reserved = {
    'severity',
    'time',
    'scope',
    'message',
    'request_id',
    'trace_id',
    'span_id',
    'error',
    'stack_trace',
  };

  /// The key a field named [key] is written under in [entry].
  ///
  /// A field that takes a [_reserved] name, or a name already in [entry], is
  /// written as `field_<key>`, so that a caller cannot forge the request
  /// identifier or the level of a line, and keeps its value all the same.
  static String _fieldKey(String key, Map<String, Object?> entry) {
    var written = key;
    while (_reserved.contains(written) || entry.containsKey(written)) {
      written = 'field_$written';
    }
    return written;
  }
}
