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

import 'package:engine/kit.dart' show coseKeyAlgorithm, verifyCoseSignature;

/// The public key of a passkey, in the COSE form WebAuthn sends (RFC
/// 9053), which checks the signatures of the passkey.
///
/// Two algorithms are asked of a passkey, and so read here: ES256, ECDSA on
/// P-256 with SHA-256, which every platform offers, and RS256, which
/// Windows Hello still uses. The kit of the engine reads the key and checks
/// its signatures, so that a passkey registered by a server in one language
/// signs in on a server in another; it checks the point of an ES256 key to
/// lie on the curve, since a point off the curve can leak a private key in
/// some implementations and proves nothing in any, and refuses an RSA
/// modulus shorter than 2048 bits.
///
/// ```dart
/// final key = CoseKey.parse(coseBytes);
/// key?.verifies(message, signature); // true or false
/// ```
final class CoseKey {
  /// The key of the COSE bytes [_bytes], of the COSE [algorithm].
  const CoseKey._(this._bytes, this.algorithm);

  /// The key [bytes] encode in COSE, or null when it is neither an ES256
  /// key on P-256 nor an RS256 key of 2048 bits at least.
  static CoseKey? parse(List<int> bytes) => switch (coseKeyAlgorithm(bytes)) {
    final algorithm? => CoseKey._(List.unmodifiable(bytes), algorithm),
    null => null,
  };

  /// The COSE bytes of this key, as the authenticator sent them.
  final List<int> _bytes;

  /// The COSE algorithm of this key, `-7` for ES256 or `-257` for RS256.
  final int algorithm;

  /// Whether [signature] is this key's signature of [message], in the form
  /// WebAuthn sends it: DER for ECDSA, the raw block for RSA.
  bool verifies(List<int> message, List<int> signature) =>
      verifyCoseSignature(_bytes, message, signature);
}
