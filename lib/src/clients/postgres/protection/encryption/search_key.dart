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
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:pointycastle/export.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The key of the blind indexes of the searchable encrypted columns, read
/// from `DATABASE_SEARCH_KEY`, 32 bytes in base64.
///
/// An encrypted value is different each time it is written, so a query
/// cannot look for an email by its ciphertext. A blind index, a keyed hash
/// stored beside it, lets `WHERE email_index = $1` find the row without the
/// database learning the value. It is not one of the encryption keys: those
/// rotate, and a rotation would change every index. Changing this one means
/// writing every searchable column again.
///
/// There is one key of 32 bytes, or none, and [pgBlindIndex] throws without
/// it.
///
/// The variable is set on the server, and `Postgres.open` hands it to
/// [use]:
///
/// ```dart
/// SearchKey.use(base64.encode(List.filled(32, 9)));
/// pgBlindIndex('ada@example.com', 'customers.email'); // the same text each time
/// ```
abstract final class SearchKey {
  /// The variable a wrong key is reported against.
  static const String _variable = 'DATABASE_SEARCH_KEY';

  /// The key in use, or null when none is set.
  static Uint8List? _key;

  /// Whether a key is set.
  static bool get configured => _key != null;

  /// Takes the key in [spec], or none when it is null or empty.
  ///
  /// Throws a [ConfigurationError] for a value that is not 32 bytes in
  /// base64.
  static void use(String? spec) {
    _key = null;
    if (spec == null || spec.trim().isEmpty) return;
    final Uint8List key;
    try {
      key = base64.decode(spec.trim());
    } on FormatException {
      throw ConfigurationError.invalid(_variable, 'a key in base64');
    }
    if (key.length != 32) {
      throw ConfigurationError.invalid(_variable, 'a key of 32 bytes');
    }
    _key = key;
  }

  /// Forgets the key, for tests.
  @visibleForTesting
  static void reset() => _key = null;
}

/// The blind index of [value] in the column [context], `table.column`: an
/// HMAC-SHA256 under the search key, in URL-safe base64 without padding.
///
/// Two equal values in one column give the same index, which an equality
/// and a unique constraint read, and the same value in two columns gives
/// two indexes, so that no index links a column to another.
///
/// Throws a [StateError] when `DATABASE_SEARCH_KEY` is not set.
String pgBlindIndex(String value, String context) {
  final key = SearchKey._key;
  if (key == null) {
    throw StateError(
      'The column $context is searchable, and DATABASE_SEARCH_KEY is not set.',
    );
  }
  final mac = HMac(SHA256Digest(), 64)..init(KeyParameter(key));
  final input = Uint8List.fromList([
    ...utf8.encode(context),
    0,
    ...utf8.encode(value),
  ]);
  final out = mac.process(input);
  return base64Url.encode(out).replaceAll('=', '');
}
