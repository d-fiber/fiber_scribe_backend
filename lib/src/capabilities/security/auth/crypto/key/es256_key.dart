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

import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

/// A private key on P-256 that signs with ECDSA and SHA-256, the ES256 of
/// JSON Web Tokens.
///
/// Apple only answers calls about a person's tokens when they carry a
/// client secret the project signs itself, with the key it downloaded as a
/// `.p8` file: this is that key, read once at startup so that a damaged
/// file is refused before the first sign-in rather than during it.
///
/// It reads the PEM of an unencrypted PKCS #8 key on P-256, as Apple gives
/// it, and signs deterministically (RFC 6979), so that no random source is
/// trusted with the key. A signature is the 64 bytes of `r` then `s`, the
/// form JSON Web Signatures carry, not DER.
///
/// ```dart
/// final key = Es256PrivateKey.fromPem(File('AuthKey_ABC123DEFG.p8').readAsStringSync());
/// final signature = key.sign(utf8.encode('$header.$claims'));
/// ```
final class Es256PrivateKey {
  /// The key whose secret scalar is [_d].
  Es256PrivateKey._(this._d);

  /// The key in [pem], with or without its `BEGIN PRIVATE KEY` lines, its
  /// line breaks real or written `\n`, as an environment variable holds it.
  ///
  /// Throws a [FormatException], quoting nothing of the key, when [pem] is
  /// not a PKCS #8 key on P-256.
  factory Es256PrivateKey.fromPem(String pem) {
    final body = pem
        .replaceAll(RegExp('-----(BEGIN|END) PRIVATE KEY-----'), '')
        .replaceAll(r'\n', '')
        .replaceAll(RegExp(r'\s'), '');
    try {
      final info = ASN1Parser(base64.decode(body)).nextObject();
      if (info case ASN1Sequence(
        elements: [
          ASN1Integer(),
          ASN1Sequence(
            elements: [
              ASN1ObjectIdentifier(objectIdentifierAsString: _ecPublicKey),
              ASN1ObjectIdentifier(objectIdentifierAsString: _p256),
            ],
          ),
          ASN1OctetString(:final octets?),
          ...,
        ],
      )) {
        final inner = ASN1Parser(octets).nextObject();
        if (inner case ASN1Sequence(
          elements: [ASN1Integer(), ASN1OctetString(octets: final d?), ...],
        ) when d.length == 32) {
          final scalar = _unsigned(d);
          if (scalar > BigInt.zero && scalar < _curve.n) {
            return Es256PrivateKey._(scalar);
          }
        }
      }
    } on Object {
      throw const FormatException('Not a PKCS #8 private key on P-256.');
    }
    throw const FormatException('Not a PKCS #8 private key on P-256.');
  }

  /// The object identifier of an elliptic curve key, `id-ecPublicKey`.
  static const String _ecPublicKey = '1.2.840.10045.2.1';

  /// The object identifier of the curve P-256, `prime256v1`.
  static const String _p256 = '1.2.840.10045.3.1.7';

  /// The curve P-256.
  static final ECDomainParameters _curve = ECCurve_secp256r1();

  /// The secret scalar of the key, between 1 and the order of the curve.
  final BigInt _d;

  /// The signature of [message], `r` then `s`, 32 bytes each.
  Uint8List sign(List<int> message) {
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter(ECPrivateKey(_d, _curve)));
    final signature =
        signer.generateSignature(Uint8List.fromList(message)) as ECSignature;
    return Uint8List.fromList([
      ..._bytes(signature.r),
      ..._bytes(signature.s),
    ]);
  }

  /// [bytes] read as an unsigned big-endian integer.
  static BigInt _unsigned(List<int> bytes) => bytes.fold(
    BigInt.zero,
    (value, byte) => (value << 8) | BigInt.from(byte),
  );

  /// [value] as 32 big-endian bytes.
  static List<int> _bytes(BigInt value) => [
    for (var shift = 248; shift >= 0; shift -= 8)
      ((value >> shift) & BigInt.from(0xff)).toInt(),
  ];
}
