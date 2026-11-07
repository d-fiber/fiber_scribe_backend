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

/// The variables a scribe server runs with.
library;

import 'dart:io';

import 'package:scribe/src/types/errors/programming_error.dart';

/// The variables the server was started with: those of the `.env` of the
/// project under `scribe dev`, under those of the process; a production
/// build reads the process alone.
///
/// Every value that changes between deployments comes from here, so the
/// code is the same on every target and only the variables change. The
/// generated server builds the environment when it starts, sets it as
/// [current], then opens Valkey with `VALKEY_URL`, so `init` and every
/// route read the same values. A required variable that is missing stops
/// the server at start-up, naming the variable, instead of failing on a
/// user request.
///
/// A variable set in the process wins over the one of the file, so a
/// target can override a value without rebuilding.
///
/// ```dart
/// final env = Environment.current;
/// final apiKey = env.get<String>('PAYMENTS_API_KEY');
/// final timeout = env.get<int>('PAYMENTS_TIMEOUT_SECONDS', fallback: 10);
/// ```
final class Environment {
  /// An environment that reads [variables], for tests and tools.
  Environment(Map<String, String> variables)
    : _variables = Map.unmodifiable(variables);

  /// The environment of the running process alone.
  ///
  /// It reads `Platform.environment`, never `String.fromEnvironment`, which
  /// only sees constants passed to the compiler and nothing the platform
  /// sets.
  factory Environment.fromPlatform() => Environment(Platform.environment);

  /// The environment of [file], the variables of an environment file, with
  /// those of the process over them, and the [sealed] values the project
  /// keeps for the environment under both.
  ///
  /// [sealed] are the values `sealedVariables` opened from the sealed file
  /// `scribe build` writes: a value of `.env` or of the process wins over
  /// one of them, so a host overrides a sealed value without rebuilding.
  ///
  /// ```dart
  /// Environment.withFile({'PORT': '8080'}, sealed: {'PORT': '9090'})
  ///     .get<int>('PORT'); // 8080
  /// ```
  factory Environment.withFile(
    Map<String, String> file, {
    Map<String, String> sealed = const {},
  }) => Environment({...sealed, ...file, ...Platform.environment});

  /// The environment the generated server opened, or null before.
  static Environment? _current;

  /// The environment of the running server, which the generated server
  /// sets before `init`.
  ///
  /// Reading it throws a [StateError] before it is set.
  static Environment get current =>
      _current ??
      (throw StateError(
        'No environment is open: the generated server sets it before init.',
      ));

  static set current(Environment environment) => _current = environment;

  /// Whether [current] is set, which is false in a test that serves routes
  /// without the generated server.
  static bool get isOpen => _current != null;

  /// The value of [name] in [current] read as a [T], or null when no
  /// environment is open or the variable is unset or blank.
  ///
  /// Code that runs both under the generated server and in a test that
  /// serves routes without it reads an optional setting this way, rather
  /// than checking [isOpen] first. Throws what [get] throws for a value
  /// that does not read as a [T].
  ///
  /// ```dart
  /// final hops = Environment.lookup<int>('TRUSTED_PROXY_HOPS') ?? 0;
  /// ```
  static T? lookup<T extends Object>(String name) => _current?.get<T?>(name);

  /// The variables, by name, as they were given.
  final Map<String, String> _variables;

  /// The value of [name] read as a [T], or [fallback] when the variable is
  /// unset or blank.
  ///
  /// [T] says both the type and whether the variable is required: a
  /// non-nullable [T] without [fallback] requires it, a nullable `T?` gives
  /// [fallback], or null, when it is unset. [T] is `String`, `int`,
  /// `double`, `bool` (`true`, `false`, `1` or `0`, in any case), `Uri` (an
  /// absolute address) or `List<String>` (comma-separated, trimmed, without
  /// empty entries), or one of them nullable.
  ///
  /// Throws a [ConfigurationError] naming the variable, never quoting its
  /// value, when it is required and unset or does not read as a [T], and
  /// an [ArgumentError] for a [T] it cannot read.
  ///
  /// ```dart
  /// final env = Environment.current;
  /// env.get<String>('VALKEY_URL'); // required
  /// env.get<int>('PORT', fallback: 8080);
  /// env.get<String?>('SENTRY_DSN'); // null when unset
  /// env.get<List<String>>('ALLOWED_ORIGINS', fallback: const []);
  /// ```
  T get<T>(String name, {T? fallback}) {
    final raw = _read(name);
    if (raw == null) {
      if (fallback != null || null is T) return fallback as T;
      throw ConfigurationError.missing(name);
    }
    return _parse<T>(name, raw);
  }

  /// [raw], the value of [name], read as a [T] by the first of
  /// [_readers] that reads it.
  T _parse<T>(String name, String raw) {
    for (final reader in _readers) {
      if (reader.reads<T>()) return reader.parse(name, raw) as T;
    }
    throw ArgumentError.value(
      T,
      'T',
      'Environment.get reads String, int, double, bool, Uri or List<String>',
    );
  }

  /// The value of [name] without its surrounding spaces, or null when it is
  /// unset or blank.
  String? _read(String name) {
    final value = _variables[name]?.trim();
    return value == null || value.isEmpty ? null : value;
  }
}

/// The types [Environment.get] reads, each with how it reads a value.
const List<_VariableReader<Object>> _readers = [
  _VariableReader<String>(_readString),
  _VariableReader<int>(_readInt),
  _VariableReader<double>(_readDouble),
  _VariableReader<bool>(_readBool),
  _VariableReader<Uri>(_readUri),
  _VariableReader<List<String>>(_readList),
];

/// How the value of a variable reads as an [X], and which type parameters
/// of [Environment.get] ask for one.
///
/// ```dart
/// const reader = _VariableReader<int>(_readInt);
/// reader.reads<int?>(); // true
/// reader.parse('PORT', '8080'); // 8080
/// ```
final class _VariableReader<X extends Object> {
  /// The reader of an [X] with [parse].
  const _VariableReader(this.parse);

  /// The value of a variable, given with its name, read as an [X].
  ///
  /// Throws a [ConfigurationError] naming the variable when the value does
  /// not read as an [X].
  final X Function(String name, String raw) parse;

  /// Whether [T] is [X] or `X?`.
  bool reads<T>() => T == X || T == _typeOf<X?>();
}

/// The type [X], to compare a type parameter with a nullable type, which
/// has no literal.
Type _typeOf<X>() => X;

/// [raw] as it was given.
String _readString(String name, String raw) => raw;

/// [raw] as a whole number.
int _readInt(String name, String raw) =>
    int.tryParse(raw) ??
    (throw ConfigurationError.invalid(name, 'a whole number'));

/// [raw] as a number.
double _readDouble(String name, String raw) =>
    double.tryParse(raw) ??
    (throw ConfigurationError.invalid(name, 'a number'));

/// [raw] as `true`, `false`, `1` or `0`, in any case.
bool _readBool(String name, String raw) => switch (raw.toLowerCase()) {
  'true' || '1' => true,
  'false' || '0' => false,
  _ => throw ConfigurationError.invalid(name, 'true, false, 1 or 0'),
};

/// [raw] as an absolute address.
Uri _readUri(String name, String raw) {
  final uri = Uri.tryParse(raw);
  if (uri == null || !uri.hasScheme) {
    throw ConfigurationError.invalid(name, 'an absolute address');
  }
  return uri;
}

/// [raw] split at its commas, each entry trimmed, without empty entries.
List<String> _readList(String name, String raw) => raw
    .split(',')
    .map((entry) => entry.trim())
    .where((entry) => entry.isNotEmpty)
    .toList(growable: false);
