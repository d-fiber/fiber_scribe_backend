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

import 'package:engine/kit.dart';
import 'package:meta/meta.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The keys that encrypt the columns declared `encrypted`, from
/// `DATABASE_ENCRYPTION_KEYS`.
///
/// A column such as a national identifier or a medical note must stay
/// unreadable in a dump, a backup or a replica handed to someone else. The
/// keys never reach the database, so a dump alone does not reveal what they
/// encrypt.
///
/// There are as many keys as the variable lists, each named by an
/// identifier of 1 to 16 letters, digits, `_` or `-`, and 32 bytes long. The
/// first key encrypts and every key decrypts, so a key is rotated by putting
/// a new one first and keeping the old one until no value it encrypted
/// remains. Each stored value names its key, so a rotation needs no
/// migration. The keys are parsed and kept by the kit of `scribe/core`, the
/// same code a TypeScript project encrypts with, so a value written by one
/// reads on the other.
///
/// The variable is set on the server, and `Postgres.open` hands it to
/// [use]:
///
/// ```sh
/// DATABASE_ENCRYPTION_KEYS=k2:<32 bytes in base64>,k1:<32 bytes in base64>
/// ```
///
/// ```dart
/// ColumnKeys.use('k1:${base64.encode(List.filled(32, 7))}');
/// final stored = pgEncrypt('1 85 05 75 123 456 78', 'patients.national_id');
/// pgDecrypt(stored, 'patients.national_id'); // '1 85 05 75 123 456 78'
/// ```
abstract final class ColumnKeys {
  /// The variable a wrong key is reported against.
  static const String _variable = 'DATABASE_ENCRYPTION_KEYS';

  /// The keys in use, or null when none is set.
  static ColumnCipher? _cipher;

  /// Whether keys were given.
  static bool get configured => _cipher != null;

  /// Uses the keys of [spec], `id:base64,id:base64`, or none when null or
  /// empty.
  ///
  /// It replaces the keys used before, so a second call does not add to the
  /// first.
  ///
  /// Throws a [ConfigurationError] for a malformed entry, an identifier
  /// given twice, or a key that is not 32 bytes.
  static void use(String? spec) {
    reset();
    if (spec == null || spec.trim().isEmpty) return;
    try {
      _cipher = ColumnCipher.parse(spec);
    } on KitFailure catch (failure) {
      throw ConfigurationError.invalid(_variable, failure.message);
    }
  }

  /// Forgets the keys, for tests.
  @visibleForTesting
  static void reset() => _cipher = null;
}

/// [value] encrypted for the column [context], `table.column`, as the text
/// stored in the database: `fiber1.<key>.<nonce, ciphertext and tag>`.
///
/// AES-256-GCM, with a random nonce of 12 bytes and [context] as the
/// associated data, so a value copied into another column does not
/// decrypt. A value copied into another row of the same column does: the
/// row is not part of the associated data, since the code `scribe_cli`
/// generates encrypts before the key of the row exists, when Postgres
/// gives it, and once for every row an update by condition reaches.
///
/// Throws a [StateError] when no key is configured.
String pgEncrypt(String value, String context) {
  final stored = ColumnKeys._cipher?.encrypt(value, context);
  if (stored == null) {
    throw StateError(
      'The column $context is encrypted, and DATABASE_ENCRYPTION_KEYS is not '
      'set.',
    );
  }
  return stored;
}

/// The value of the column [context] that [stored] holds, decrypted.
///
/// Only a value [pgEncrypt] wrote is answered. Anyone who can write the
/// database, through a stolen password, a restored dump or another service
/// on the same server, could otherwise put a plain text in an encrypted
/// column and have it read as authentic; the tag of AES-GCM is what proves
/// a value came from a holder of the keys, and a text without it proves
/// nothing. scribe has no deployment whose encrypted columns hold plain
/// text, so no value is let through for the sake of an older one.
///
/// Throws a [StateError] naming [context], never the value, for a text
/// that is not a value of this format, for a key that is not configured,
/// and for a value that does not decrypt, altered or moved from another
/// column. A read of a row that holds one fails with it, rather than
/// answer the row without the column.
///
/// ```dart
/// pgDecrypt(pgEncrypt('sk_live_123', 'orders.api_token'), 'orders.api_token'); // 'sk_live_123'
/// pgDecrypt('sk_live_123', 'orders.api_token'); // throws a StateError
/// ```
String pgDecrypt(Object? stored, String context) {
  final text = stored! as String;
  return switch ((ColumnKeys._cipher ?? _noKeys).decrypt(text, context)) {
    DecryptedColumn(:final value) => value,
    NotEncryptedColumn() => throw StateError(
      'A value of $context is not encrypted: it was written into the '
      'database without the keys.',
    ),
    UnknownColumnKey(:final id) => throw StateError(
      'A value of $context was encrypted with the key $id, which is not in '
      'DATABASE_ENCRYPTION_KEYS.',
    ),
    AlteredColumn() => throw StateError(
      'A value of $context does not decrypt: it was altered, or written for '
      'another column.',
    ),
  };
}

/// A cipher without keys, which reads a stored value without decrypting
/// it, so that [pgDecrypt] names what it found when no key is set.
final ColumnCipher _noKeys = ColumnCipher.parse('');
