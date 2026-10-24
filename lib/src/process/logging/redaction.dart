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

import 'package:engine/kit.dart' as kit;

/// Masks values whose key gives away a secret before they reach a log line.
///
/// Structured fields are masked by key with [redact]. Free text, such as the
/// text of an error that quotes the URL or the body it failed on, is masked
/// with [redactText], which knows the shapes a secret takes inside a
/// sentence: the user information of a URL, an `Authorization` scheme
/// followed by its credential, and a value after a name that gives the
/// secret away, whether written `name=value` as in a query string,
/// `name: value` as in a header or a printed map, or `"name": "value"` as
/// in JSON.
///
/// The rules live in the kit of `scribe/core`, which a TypeScript project
/// reaches too, so that both mask the same text the same way. A call costs
/// a few hundred nanoseconds more than the scan itself for a short text
/// with nothing to mask, and less than a scan in Dart for a long one.
///
/// ```dart
/// Redaction.redact({'password': 'hunter2'}); // {password: [redacted]}
/// Redaction.redactText('postgres://app:hunter2@db/x');
/// // postgres://[redacted]@db/x
/// ```
abstract final class Redaction {
  /// What a masked value is replaced with.
  static const String mask = kit.redactionMask;

  /// The verdicts of [isSensitiveKey] already reached, by key, up to
  /// [_verdictLimit] of them.
  ///
  /// A process logs the same few field names again and again; keeping the
  /// verdict saves a call of the kit per field. The limit keeps names that
  /// come from outside, such as the keys of a logged JSON body, from
  /// growing it without end.
  static final Map<String, bool> _verdicts = {};

  /// How many verdicts [_verdicts] keeps, 512.
  static const int _verdictLimit = 512;

  /// Whether a field named [key] may hold a secret.
  ///
  /// The comparison ignores case, dashes and underscores, so `X-Api-Key` and
  /// `apiKey` are both caught.
  ///
  /// ```dart
  /// Redaction.isSensitiveKey('refresh_token'); // true
  /// Redaction.isSensitiveKey('key'); // true
  /// Redaction.isSensitiveKey('cache_key_count'); // false
  /// ```
  static bool isSensitiveKey(String key) {
    if (_verdicts[key] case final verdict?) return verdict;
    final verdict = kit.isSensitiveKey(key);
    if (_verdicts.length < _verdictLimit) _verdicts[key] = verdict;
    return verdict;
  }

  /// A copy of [fields] where every sensitive value, at any depth, is masked,
  /// and every text keeps its words but not the credentials it quotes, as
  /// [redactText] masks them: a field named `reason` often holds the text of
  /// an error that names the URL it failed on. A value that is neither a
  /// map, a list, a text, a number, a boolean nor null becomes its masked
  /// text.
  static Map<String, Object?> redact(Map<String, Object?> fields) => {
    for (final MapEntry(:key, :value) in fields.entries)
      key: isSensitiveKey(key) ? mask : _redactValue(value),
  };

  /// A copy of [text] where every credential it quotes is masked.
  ///
  /// The user information of a URL (`scheme://user:password@`), the
  /// credential after `Bearer` or `Basic`, and the value after a name that
  /// [isSensitiveKey] catches, followed by `=` or `:`, are each replaced
  /// with [mask]; the rest of the text is kept, so the line still says what
  /// failed. A value after `=` runs to a space, `&`, `;` or `,`; a value
  /// after `:` runs to the end of the line, `,`, `;` or `}`; a quoted
  /// value runs to its closing quote. Masking errs on the side of the
  /// secret: `token: expired` loses its last word.
  ///
  /// ```dart
  /// Redaction.redactText('GET /x?token=abc&page=2');
  /// // GET /x?token=[redacted]&page=2
  /// Redaction.redactText('{"password":"hunter2","name":"ada"}');
  /// // {"password":[redacted],"name":"ada"}
  /// ```
  static String redactText(String text) =>
      text.isEmpty ? text : kit.redactText(text);

  /// [value] with every secret it holds masked, at any depth, a text by
  /// [redactText].
  ///
  /// A value JSON cannot hold as it is, a [Uri], a set, a map whose keys are
  /// not strings or any other object, is written by its text, the way a
  /// log line renders it, and that text is masked too: a [Uri] of a
  /// database prints its password, and a printed map its tokens.
  static Object? _redactValue(Object? value) => switch (value) {
    final Map<String, Object?> map => redact(map),
    final List<Object?> list => list.map(_redactValue).toList(),
    final String text => redactText(text),
    null || num() || bool() => value,
    _ => redactText(textOf(value)),
  };

  /// The text of [value], or its type when its `toString` throws.
  ///
  /// A log line renders errors, traces and field values of any type,
  /// often thrown or built by code of the project. A `toString` that throws
  /// would make the logger throw in turn, in the middle of a catch block:
  /// the line is lost, and what was handling the failure, a queue that
  /// buries a job out of attempts for one, fails with it and starts again
  /// without end. The type keeps the line useful and readable.
  ///
  /// ```dart
  /// Redaction.textOf(StateError('closed')); // Bad state: closed
  /// Redaction.textOf(unprintable); // Unprintable (its toString threw)
  /// ```
  static String textOf(Object value) {
    try {
      return value.toString();
    } on Object {
      return '${value.runtimeType} (its toString threw)';
    }
  }
}
