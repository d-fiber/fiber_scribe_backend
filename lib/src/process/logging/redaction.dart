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
/// The text is scanned by hand rather than by regular expressions: a binary
/// compiled ahead of time interprets them, and three of them cost about
/// 13 µs for a 60-character sentence there, most of a log line.
///
/// ```dart
/// Redaction.redact({'password': 'hunter2'}); // {password: [redacted]}
/// Redaction.redactText('postgres://app:hunter2@db/x');
/// // postgres://[redacted]@db/x
/// ```
abstract final class Redaction {
  /// What a masked value is replaced with.
  static const String mask = '[redacted]';

  /// The words that, found anywhere in a key once case, dashes and
  /// underscores are ignored, mark its value as a secret.
  static const List<String> _sensitiveWords = [
    'password',
    'passwd',
    'passphrase',
    'pwd',
    'secret',
    'token',
    'authorization',
    'cookie',
    'apikey',
    'privatekey',
    'signature',
    'credential',
    'jwt',
    'sessionid',
    'csrf',
    'xsrf',
  ];

  /// The short names that mark a secret only as the whole key, since inside
  /// a longer word they name something else: `key` in `cache_key_count`,
  /// `auth` in `author`.
  static const Set<String> _sensitiveNames = {
    'key',
    'sig',
    'otp',
    'pin',
    'auth',
  };

  /// An `Authorization` scheme and the credential that follows it, in any
  /// case, since HTTP reads the scheme without case, or the subprotocol
  /// `bearer.<token>` a WebSocket carries its token in.
  static final RegExp _scheme = RegExp(
    r'\b(bearer|basic)(?:[ \t]+|\.)[^\s,;]+',
    caseSensitive: false,
  );

  /// The verdicts of [isSensitiveKey] already reached, by key, up to
  /// [_verdictLimit] of them.
  ///
  /// A process logs the same few field names again and again; keeping the
  /// verdict saves a dozen searches per field. The limit keeps names that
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
    final verdict = _judge(key);
    if (_verdicts.length < _verdictLimit) _verdicts[key] = verdict;
    return verdict;
  }

  /// Whether [key] names a secret, as [isSensitiveKey] answers it.
  static bool _judge(String key) {
    var normalized = key.toLowerCase();
    if (normalized.contains('-') || normalized.contains('_')) {
      normalized = normalized.replaceAll('-', '').replaceAll('_', '');
    }
    return _sensitiveNames.contains(normalized) ||
        _sensitiveWords.any(normalized.contains);
  }

  /// A copy of [fields] where every sensitive value, at any depth, is masked,
  /// and every text keeps its words but not the credentials it quotes, as
  /// [redactText] masks them: a field named `reason` often holds the text of
  /// an error that names the URL it failed on.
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
      _maskAssignments(_maskSchemes(_maskUserInfo(text)));

  /// [value] with every secret it holds masked, at any depth, a text by
  /// [redactText].
  static Object? _redactValue(Object? value) => switch (value) {
    final Map<String, Object?> map => redact(map),
    final List<Object?> list => list.map(_redactValue).toList(),
    final String text => redactText(text),
    _ => value,
  };

  /// [text] with the user information of each URL masked: what lies
  /// between `://` and an `@`, when no space or slash comes before the
  /// `@`.
  static String _maskUserInfo(String text) {
    var separator = text.indexOf('://');
    if (separator < 0) return text;
    final out = StringBuffer();
    var copied = 0;
    while (separator >= 0) {
      final start = separator + 3;
      var end = start;
      while (end < text.length && !_endsUserInfo(text.codeUnitAt(end))) {
        end++;
      }
      if (end > start && end < text.length && text.codeUnitAt(end) == 0x40) {
        out
          ..write(text.substring(copied, start))
          ..write(mask);
        copied = end;
      }
      separator = text.indexOf('://', end);
    }
    return (out..write(text.substring(copied))).toString();
  }

  /// [text] with the credential after each `Bearer` or `Basic` masked.
  static String _maskSchemes(String text) => text.replaceAllMapped(
    _scheme,
    (match) => '${match[1]} $mask',
  );

  /// [text] with the value after each sensitive name followed by `=` or
  /// `:` masked, as [redactText] describes.
  ///
  /// Each separator is looked at once, and the name before it is read
  /// backwards no further than the previous separator, so the scan is
  /// linear in the length of [text] whatever it holds.
  static String _maskAssignments(String text) {
    StringBuffer? out;
    var copied = 0;
    var index = 0;
    while (index < text.length) {
      final separator = text.codeUnitAt(index);
      if (separator != 0x3d && separator != 0x3a) {
        index++;
        continue;
      }
      final name = _nameBefore(text, index, copied);
      var start = index + 1;
      while (start < text.length && _isBlank(text.codeUnitAt(start))) {
        start++;
      }
      final end = _valueEnd(text, start, afterColon: separator == 0x3a);
      if (name == null || end == start || !isSensitiveKey(name)) {
        index++;
        continue;
      }
      (out ??= StringBuffer())
        ..write(text.substring(copied, start))
        ..write(mask);
      copied = end;
      index = end;
    }
    if (out == null) return text;
    return (out..write(text.substring(copied))).toString();
  }

  /// The name that ends before the separator at [separator] in [text],
  /// past spaces and one quote, read no further back than [floor]; or null
  /// when no name character comes before it.
  static String? _nameBefore(String text, int separator, int floor) {
    var end = separator;
    while (end > floor && _isBlank(text.codeUnitAt(end - 1))) {
      end--;
    }
    if (end > floor && _isQuote(text.codeUnitAt(end - 1))) end--;
    var start = end;
    while (start > floor && _isNameCharacter(text.codeUnitAt(start - 1))) {
      start--;
    }
    return start == end ? null : text.substring(start, end);
  }

  /// Where the value that starts at [start] in [text] ends: after its
  /// closing quote when it is quoted, otherwise at the first character that
  /// ends a value after `:`, when [afterColon], or after `=`.
  static int _valueEnd(String text, int start, {required bool afterColon}) {
    if (start >= text.length) return start;
    final quote = text.codeUnitAt(start);
    if (_isQuote(quote)) {
      for (var index = start + 1; index < text.length; index++) {
        final unit = text.codeUnitAt(index);
        if (unit == 0x5c) {
          index++;
        } else if (unit == quote) {
          return index + 1;
        }
      }
      return text.length;
    }
    var end = start;
    while (end < text.length &&
        !(afterColon
            ? _endsValueAfterColon(text.codeUnitAt(end))
            : _endsValueAfterEquals(text.codeUnitAt(end)))) {
      end++;
    }
    return end;
  }

  /// Whether [unit] ends the user information of a URL: a space, `/` or
  /// `@`.
  static bool _endsUserInfo(int unit) =>
      unit == 0x2f || unit == 0x40 || unit <= 0x20;

  /// Whether [unit] ends a value written after `=`: a space, `&`, `;` or
  /// `,`.
  static bool _endsValueAfterEquals(int unit) =>
      unit <= 0x20 || unit == 0x26 || unit == 0x3b || unit == 0x2c;

  /// Whether [unit] ends a value written after `:`: a line break, `,`, `;`
  /// or `}`.
  ///
  /// A `]` does not end it, since the value may be a credential this class
  /// already replaced with [mask].
  static bool _endsValueAfterColon(int unit) =>
      unit == 0x0a ||
      unit == 0x0d ||
      unit == 0x2c ||
      unit == 0x3b ||
      unit == 0x7d;

  /// Whether [unit] is a space or a tab.
  static bool _isBlank(int unit) => unit == 0x20 || unit == 0x09;

  /// Whether [unit] is a double or a single quote.
  static bool _isQuote(int unit) => unit == 0x22 || unit == 0x27;

  /// Whether [unit] may be part of a name: a letter, a digit, `_`, `.` or
  /// `-`.
  static bool _isNameCharacter(int unit) =>
      (unit >= 0x61 && unit <= 0x7a) ||
      (unit >= 0x41 && unit <= 0x5a) ||
      (unit >= 0x30 && unit <= 0x39) ||
      unit == 0x5f ||
      unit == 0x2e ||
      unit == 0x2d;
}
