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

import 'package:engine/kit.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The name of the file of sealed values `scribe build` writes into the
/// working directory of the server.
const String sealedFileName = 'environment.sealed.json';

/// The variables the sealed file of [directory] holds for the environment
/// the server runs in, opened with its private key; none when there is no
/// file, no key, or a file of another environment.
///
/// A project keeps in its database `scribe` the value of each variable per
/// environment, sealed with the public key of that environment
/// (`.claude/scribe/scribe_cli/sealed_values.md`); `scribe build` writes
/// those of one environment into `environment.sealed.json`, and the server
/// opens them here when it starts, before `Environment.current` is built.
/// The environment is `SCRIBE_ENVIRONMENT` of [variables], or the one the
/// file names; its key is `SCRIBE_PRIVATE_KEY_<ENV>` of [variables], the
/// variables of the process and of `.env`. A file without its key leaves
/// its variables absent, so a required one stops the server by its name,
/// as any missing variable does.
///
/// Throws a [FormatException] naming the file for one that is not the
/// JSON of a sealed file, and a [ConfigurationError] naming the variable
/// and the environment for a value the key does not open, or for a key
/// that is not 32 bytes in base64url. The value is never quoted.
///
/// ```dart
/// // environment.sealed.json holds {"environment": "production",
/// //   "values": {"MAIL_FROM": "scribe:v1:..."}}
/// sealedVariables({'SCRIBE_PRIVATE_KEY_PRODUCTION': key});
/// // {MAIL_FROM: hello@example.com}
/// ```
Map<String, String> sealedVariables(
  Map<String, String> variables, {
  Directory? directory,
}) {
  final file = File('${(directory ?? Directory.current).path}/$sealedFileName');
  if (!file.existsSync()) return const {};
  final (fileEnvironment, values) = _read(file);
  final environment = switch (variables['SCRIBE_ENVIRONMENT']?.trim()) {
    final named? when named.isNotEmpty => named,
    _ => fileEnvironment,
  };
  if (environment != fileEnvironment) return const {};
  final keyVariable = ConfigurationError.privateKeyVariable(environment);
  final privateKey = variables[keyVariable]?.trim();
  if (privateKey == null || privateKey.isEmpty) return const {};
  return {
    for (final MapEntry(key: variable, value: sealed) in values.entries)
      variable: _opened(sealed, variable, environment, privateKey, keyVariable),
  };
}

/// The environment and the sealed values [file] holds.
///
/// Throws a [FormatException] naming the file for another shape.
(String, Map<String, String>) _read(File file) {
  final Object? json;
  try {
    json = jsonDecode(file.readAsStringSync());
  } on FormatException {
    throw const FormatException('$sealedFileName is not JSON.');
  }
  return switch (json) {
    {
      'environment': final String environment,
      'values': final Map<String, Object?> values,
    }
        when values.values.every((value) => value is String) =>
      (environment, values.cast<String, String>()),
    _ => throw const FormatException(
      '$sealedFileName holds {"environment": "...", "values": {"NAME": "scribe:v1:..."}}.',
    ),
  };
}

/// The value [sealed] holds for [variable] in [environment], opened with
/// [privateKey], which [keyVariable] holds.
///
/// Throws a [ConfigurationError] for a value that does not open, or for a
/// key that is not one.
String _opened(
  String sealed,
  String variable,
  String environment,
  String privateKey,
  String keyVariable,
) {
  final String? value;
  try {
    value = openSealedValue(
      sealed,
      variable: variable,
      environment: environment,
      privateKey: privateKey,
    );
  } on KitFailure catch (failure) {
    throw ConfigurationError.invalid(keyVariable, failure.message);
  }
  return value ?? (throw ConfigurationError.unsealed(variable, environment));
}
