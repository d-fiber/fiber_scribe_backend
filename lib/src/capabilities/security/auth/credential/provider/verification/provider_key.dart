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

import 'package:scribe/src/capabilities/security/auth/credential/passkey/encoding/cose_key.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/key/rsa_public_key.dart';

/// A key a provider publishes in its key set, made for one algorithm: an
/// RSA key checks RS256 signatures, an EC key on P-256 checks ES256.
///
/// A key used for an algorithm its owner did not make it for is how a
/// verifier gets fooled into checking an HMAC with a public key, so each
/// case checks its own algorithm only, and [fromJwk] leaves out a key
/// whose `use` is not `sig` or whose `alg` names another algorithm.
///
/// ```dart
/// final (id, key) = ProviderKey.fromJwk(entry)!;
/// key.algorithm; // RS256
/// key.verifies(utf8.encode('$header.$claims'), signature);
/// ```
sealed class ProviderKey {
  /// A key, one of [RsaProviderKey] and [EcProviderKey].
  const ProviderKey();

  /// The key identifier and the key the JSON Web Key [entry] describes, or
  /// null when it is not a signing key this verifier reads: an RSA key of
  /// less than 2048 bits, an EC point off P-256, a key for encryption, or
  /// one that names another algorithm.
  static (String, ProviderKey)? fromJwk(Object? entry) {
    if (entry is! Map<String, Object?>) return null;
    final use = entry['use'];
    if (use != null && use != 'sig') return null;
    final named = entry['alg'];
    final ProviderKey? key;
    final String id;
    try {
      switch (entry) {
        case {
          'kty': 'RSA',
          'kid': final String kid,
          'n': final String n,
          'e': final String e,
        }:
          id = kid;
          key = RsaProviderKey.of(RsaPublicKey.fromJwk(n, e));
        case {
          'kty': 'EC',
          'crv': 'P-256',
          'kid': final String kid,
          'x': final String x,
          'y': final String y,
        }:
          id = kid;
          key = EcProviderKey.of(decodeBase64Url(x), decodeBase64Url(y));
        default:
          return null;
      }
    } on FormatException {
      return null;
    }
    if (key == null || (named != null && named != key.algorithm)) return null;
    return (id, key);
  }

  /// The algorithm this key checks, `RS256` or `ES256`.
  String get algorithm;

  /// Whether [signature] is this key's signature of [message].
  bool verifies(List<int> message, List<int> signature);
}

/// An RSA key of 2048 bits or more, which checks RS256 signatures.
final class RsaProviderKey extends ProviderKey {
  /// The key [_key].
  const RsaProviderKey._(this._key);

  /// The key [key], or null when its modulus is shorter than 2048 bits,
  /// which a provider no longer signs with.
  static RsaProviderKey? of(RsaPublicKey key) =>
      key.modulus.bitLength < 2048 ? null : RsaProviderKey._(key);

  /// The public key.
  final RsaPublicKey _key;

  @override
  String get algorithm => 'RS256';

  @override
  bool verifies(List<int> message, List<int> signature) =>
      _key.verifies(message, signature);
}

/// An EC key on P-256, which checks ES256 signatures in the form of JSON
/// Web Signatures, `r` then `s`.
final class EcProviderKey extends ProviderKey {
  /// The key [_key].
  const EcProviderKey._(this._key);

  /// The key of the point ([x], [y]), or null when it is not on P-256.
  static EcProviderKey? of(List<int> x, List<int> y) {
    if (x.length != 32 || y.length != 32) return null;
    final key = Es256Key.of(Uint8List.fromList(x), Uint8List.fromList(y));
    return key == null ? null : EcProviderKey._(key);
  }

  /// The public key.
  final Es256Key _key;

  @override
  String get algorithm => 'ES256';

  @override
  bool verifies(List<int> message, List<int> signature) =>
      _key.verifiesJose(message, signature);
}
