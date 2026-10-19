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
/// The kit of `scribe/core` derives the key and seals, as it does for a
/// TypeScript project.
///
/// ```dart
/// final box = SealedBox(settings.tokenSecret, 'totp v1');
/// final sealed = box.seal(secret, 'account:$id');
/// box.open(sealed, 'account:$id'); // secret
/// ```
final class SealedBox {
  /// A box keyed by [secret] for [purpose], whose key is derived from both.
  SealedBox(String secret, String purpose) : _box = SecretBox(secret, purpose);

  /// The box of the kit, which holds the key.
  final SecretBox _box;

  /// [plain] sealed for [context], in base64url: the nonce, the ciphertext
  /// and the tag.
  String seal(List<int> plain, String context) => _box.seal(plain, context);

  /// The bytes [sealed] holds for [context], or null when it does not open:
  /// altered, sealed for another context, or under another key.
  List<int>? open(String sealed, String context) => _box.open(sealed, context);
}
