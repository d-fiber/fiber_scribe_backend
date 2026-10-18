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

import 'package:pointycastle/export.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/encoding/cbor.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/key/rsa_public_key.dart';

/// The public key of a passkey, in the COSE form WebAuthn sends (RFC
/// 9053), which checks the signatures of the passkey.
///
/// Two algorithms are asked of a passkey, and so read here: ES256, ECDSA on
/// P-256 with SHA-256, which every platform offers, and RS256, which
/// Windows Hello still uses. The point of an ES256 key is checked to lie on
/// the curve before it is used, since a point off the curve can leak a
/// private key in some implementations and proves nothing in any.
///
/// ```dart
/// final key = CoseKey.parse(coseBytes);
/// key?.verifies(message, signature); // true or false
/// ```
sealed class CoseKey {
  /// A key, built by one of the two subclasses.
  const CoseKey();

  /// The key [bytes] encode in COSE, or null when it is neither an ES256
  /// key on P-256 nor an RS256 key of 2048 bits at least.
  static CoseKey? parse(List<int> bytes) {
    final Object? map;
    try {
      map = Cbor.decode(bytes).$1;
    } on FormatException {
      return null;
    }
    return switch (map) {
      {1: 2, 3: -7, -1: 1, -2: final Uint8List x, -3: final Uint8List y}
          when x.length == 32 && y.length == 32 =>
        Es256Key.of(x, y),
      {1: 3, 3: -257, -1: final Uint8List n, -2: final Uint8List e} => _rsa(
        n,
        e,
      ),
      _ => null,
    };
  }

  /// The COSE algorithm of this key, `-7` or `-257`.
  int get algorithm;

  /// Whether [signature] is this key's signature of [message], in the form
  /// WebAuthn sends it: DER for ECDSA, the raw block for RSA.
  bool verifies(List<int> message, List<int> signature);

  /// The RS256 key of modulus [n] and exponent [e], or null when its
  /// modulus is shorter than 2048 bits.
  static CoseKey? _rsa(Uint8List n, Uint8List e) {
    final key = RsaPublicKey(_integer(n), _integer(e));
    return key.modulus.bitLength < 2048 ? null : Rs256Key(key);
  }
}

/// An ECDSA key on P-256 with SHA-256, COSE algorithm `-7`.
final class Es256Key extends CoseKey {
  /// The key of the point already checked to lie on the curve.
  Es256Key._(this._point);

  /// The key of the point ([x], [y]), or null when it is not on P-256.
  static Es256Key? of(Uint8List x, Uint8List y) {
    final px = _integer(x);
    final py = _integer(y);
    if (px >= _p || py >= _p) return null;
    final left = (py * py) % _p;
    final right = (px * px * px + _a * px + _b) % _p;
    if (left != right) return null;
    return Es256Key._(_curve.curve.createPoint(px, py));
  }

  /// The domain of P-256.
  static final ECDomainParameters _curve = ECCurve_secp256r1();

  /// The prime of the field of P-256.
  static final BigInt _p = BigInt.parse(
    'ffffffff00000001000000000000000000000000ffffffffffffffffffffffff',
    radix: 16,
  );

  /// The coefficient `a` of P-256, `p - 3`.
  static final BigInt _a = _p - BigInt.from(3);

  /// The coefficient `b` of P-256.
  static final BigInt _b = BigInt.parse(
    '5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b',
    radix: 16,
  );

  /// The order of the group of P-256.
  static final BigInt _n = BigInt.parse(
    'ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551',
    radix: 16,
  );

  /// The public point.
  final ECPoint _point;

  @override
  int get algorithm => -7;

  @override
  bool verifies(List<int> message, List<int> signature) {
    final rs = _derSignature(signature);
    return rs != null && _verifiesPair(message, rs.$1, rs.$2);
  }

  /// Whether [signature], the 64 bytes of `r` then `s` that a JSON Web
  /// Signature carries, is this key's ES256 signature of [message].
  ///
  /// An identity token signed ES256 by an OpenID Connect provider carries
  /// its signature in this form rather than in the DER of WebAuthn.
  ///
  /// ```dart
  /// key.verifiesJose(utf8.encode('$header.$claims'), decodeBase64Url(parts[2]));
  /// ```
  bool verifiesJose(List<int> message, List<int> signature) =>
      signature.length == 64 &&
      _verifiesPair(
        message,
        _integer(signature.sublist(0, 32)),
        _integer(signature.sublist(32)),
      );

  /// Whether ([r], [s]) is this key's signature of [message], both in the
  /// order of the group as ECDSA requires.
  bool _verifiesPair(List<int> message, BigInt r, BigInt s) {
    if (r <= BigInt.zero || r >= _n || s <= BigInt.zero || s >= _n) {
      return false;
    }
    final signer = ECDSASigner(SHA256Digest())
      ..init(false, PublicKeyParameter(ECPublicKey(_point, _curve)));
    return signer.verifySignature(
      Uint8List.fromList(message),
      ECSignature(r, s),
    );
  }

  /// The integers `r` and `s` of a DER `SEQUENCE` of two `INTEGER`s, or
  /// null when [der] is not exactly that.
  static (BigInt, BigInt)? _derSignature(List<int> der) {
    if (der.length < 8 || der.length > 72 || der[0] != 0x30) return null;
    if (der[1] != der.length - 2) return null;
    var offset = 2;
    final values = <BigInt>[];
    for (var index = 0; index < 2; index++) {
      if (offset + 2 > der.length || der[offset] != 0x02) return null;
      final length = der[offset + 1];
      offset += 2;
      if (length == 0 || length > 33 || offset + length > der.length) {
        return null;
      }
      values.add(_integer(der.sublist(offset, offset + length)));
      offset += length;
    }
    if (offset != der.length) return null;
    return (values[0], values[1]);
  }
}

/// An RSA key with PKCS #1 v1.5 and SHA-256, COSE algorithm `-257`.
final class Rs256Key extends CoseKey {
  /// The key [_key].
  const Rs256Key(this._key);

  /// The public key, which checks RS256 signatures.
  final RsaPublicKey _key;

  @override
  int get algorithm => -257;

  @override
  bool verifies(List<int> message, List<int> signature) =>
      _key.verifies(message, signature);
}

/// The unsigned big-endian integer [bytes] encode.
BigInt _integer(List<int> bytes) {
  var value = BigInt.zero;
  for (final byte in bytes) {
    value = (value << 8) | BigInt.from(byte);
  }
  return value;
}
