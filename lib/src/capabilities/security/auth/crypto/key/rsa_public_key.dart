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

import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';

/// An RSA public key, which checks RS256 signatures.
///
/// Google and Apple sign their identity tokens with RSASSA-PKCS1-v1_5 and
/// SHA-256 (RFC 8017), and publish the keys as JSON Web Keys. Checking a
/// signature only uses the public half, so it is written here with the
/// integers of the SDK rather than with a cryptography package: raise the
/// signature to the public exponent, and compare the result with the exact
/// encoding the digest must have. Nothing secret is handled, so the
/// comparison need not be constant-time.
///
/// ```dart
/// final key = RsaPublicKey.fromJwk(jwk['n']! as String, jwk['e']! as String);
/// key.verifies(utf8.encode('$header.$payload'), signature); // true or false
/// ```
@immutable
final class RsaPublicKey {
  /// The key of modulus [modulus] and exponent [exponent].
  const RsaPublicKey(this.modulus, this.exponent);

  /// The key a JSON Web Key describes, from its base64url `n` and `e`.
  factory RsaPublicKey.fromJwk(String n, String e) =>
      RsaPublicKey(_integer(decodeBase64Url(n)), _integer(decodeBase64Url(e)));

  /// The modulus, 2048 bits at least for [verifies] to accept anything.
  final BigInt modulus;

  /// The public exponent.
  final BigInt exponent;

  /// The DER prefix of a SHA-256 `DigestInfo`.
  static const List<int> _sha256Info = [
    0x30,
    0x31,
    0x30,
    0x0d,
    0x06,
    0x09,
    0x60,
    0x86,
    0x48,
    0x01,
    0x65,
    0x03,
    0x04,
    0x02,
    0x01,
    0x05,
    0x00,
    0x04,
    0x20,
  ];

  /// Whether [signature] is this key's RS256 signature of [message].
  ///
  /// A key whose modulus is shorter than 2048 bits verifies nothing.
  bool verifies(List<int> message, List<int> signature) {
    final length = (modulus.bitLength + 7) >> 3;
    if (signature.length != length || modulus.bitLength < 2048) return false;
    final value = _integer(signature);
    if (value >= modulus) return false;
    final encoded = _bytes(value.modPow(exponent, modulus), length);
    final digest = sha256.convert(message).bytes;
    final padding = length - 3 - _sha256Info.length - digest.length;
    if (padding < 8) return false;
    final expected = [
      0x00,
      0x01,
      ...List.filled(padding, 0xff),
      0x00,
      ..._sha256Info,
      ...digest,
    ];
    for (var index = 0; index < length; index++) {
      if (encoded[index] != expected[index]) return false;
    }
    return true;
  }

  /// The unsigned big-endian integer [bytes] encode.
  static BigInt _integer(List<int> bytes) {
    var value = BigInt.zero;
    for (final byte in bytes) {
      value = (value << 8) | BigInt.from(byte);
    }
    return value;
  }

  /// [value] as [length] big-endian bytes, padded with zeros on the left.
  static Uint8List _bytes(BigInt value, int length) {
    final out = Uint8List(length);
    var rest = value;
    for (var index = length - 1; index >= 0; index--) {
      out[index] = (rest & BigInt.from(0xff)).toInt();
      rest >>= 8;
    }
    return out;
  }
}
