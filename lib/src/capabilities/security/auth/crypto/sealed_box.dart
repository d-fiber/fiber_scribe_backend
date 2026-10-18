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
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/digests.dart';

/// A secret that `auth` must read back, kept in the database encrypted
/// with AES-256-GCM under a key derived from the token secret.
///
/// Most secrets of `auth` are stored as a digest, which nothing reads back.
/// The secret of an authenticator app cannot be: every code is computed
/// from it. It is sealed instead, with a random nonce of 12 bytes and the
/// row it belongs to as associated data, so a sealed value copied into the
/// row of another account does not open, and a copy of the table without
/// `TOKEN_SECRET` gives nothing. The key comes from `TOKEN_SECRET`, which
/// already travels with the data, so no key is added to the environment.
///
/// ```dart
/// final box = SealedBox(settings.tokenSecret, 'totp v1');
/// final sealed = box.seal(secret, 'account:$id');
/// box.open(sealed, 'account:$id'); // secret
/// ```
final class SealedBox {
  /// A box keyed by [secret] for [purpose], whose key is derived from both.
  SealedBox(String secret, String purpose)
    : _key = Uint8List.fromList(deriveKey(secret, 'sealed $purpose'));

  /// The source of the nonces, secure since a nonce used twice under one
  /// key breaks AES-GCM.
  static final Random _random = Random.secure();

  /// The AES-256 key.
  final Uint8List _key;

  /// [plain] sealed for [context], in base64url: the nonce, the ciphertext
  /// and the tag.
  String seal(List<int> plain, String context) {
    final nonce = Uint8List.fromList(
      List.generate(12, (_) => _random.nextInt(256)),
    );
    final sealed = _cipher(nonce, context, encrypt: true).process(
      Uint8List.fromList(plain),
    );
    return base64Url.encode([...nonce, ...sealed]);
  }

  /// The bytes [sealed] holds for [context], or null when it does not open:
  /// altered, sealed for another context, or under another key.
  List<int>? open(String sealed, String context) {
    try {
      final bytes = base64Url.decode(sealed);
      if (bytes.length < 12 + 16) return null;
      return _cipher(
        Uint8List.sublistView(bytes, 0, 12),
        context,
        encrypt: false,
      ).process(Uint8List.sublistView(bytes, 12));
    } on Object {
      return null;
    }
  }

  /// An AES-256-GCM cipher on [nonce], with a tag of 128 bits and
  /// [context] as associated data, set to encrypt when [encrypt].
  GCMBlockCipher _cipher(
    Uint8List nonce,
    String context, {
    required bool encrypt,
  }) => GCMBlockCipher(AESEngine())
    ..init(
      encrypt,
      AEADParameters(
        KeyParameter(_key),
        128,
        nonce,
        Uint8List.fromList(utf8.encode(context)),
      ),
    );
}
