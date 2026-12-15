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

import 'package:crypto/crypto.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:pointycastle/export.dart';

/// [value] in CBOR, for the booleans, null, integers, byte strings, texts,
/// lists and maps a test authenticator writes.
List<int> encodeCbor(Object? value) {
  List<int> head(int major, int argument) {
    if (argument < 24) return [major << 5 | argument];
    if (argument < 0x100) return [major << 5 | 24, argument];
    if (argument < 0x10000) {
      return [major << 5 | 25, argument >> 8, argument & 0xff];
    }
    return [
      major << 5 | 26,
      for (var shift = 24; shift >= 0; shift -= 8) (argument >> shift) & 0xff,
    ];
  }

  return switch (value) {
    false => [0xf4],
    true => [0xf5],
    null => [0xf6],
    final int number when number >= 0 => head(0, number),
    final int number => head(1, -1 - number),
    final Uint8List bytes => [...head(2, bytes.length), ...bytes],
    final String text => [
      ...head(3, utf8.encode(text).length),
      ...utf8.encode(text),
    ],
    final List<Object?> list => [
      ...head(4, list.length),
      for (final item in list) ...encodeCbor(item),
    ],
    final Map<Object?, Object?> map => [
      ...head(5, map.length),
      for (final MapEntry(:key, value: item) in map.entries) ...[
        ...encodeCbor(key),
        ...encodeCbor(item),
      ],
    ],
    _ => throw ArgumentError.value(value, 'value', 'not written in CBOR'),
  };
}

/// An authenticator in memory, which makes passkeys on P-256 and signs as
/// a browser would hand them over, for tests that cannot touch a real one.
final class VirtualAuthenticator {
  /// An authenticator whose browser serves [origin], making passkeys for
  /// [rpId].
  VirtualAuthenticator({
    this.origin = 'https://app.example.com',
    this.rpId = 'app.example.com',
  });

  /// The origin the browser writes into the client data.
  String origin;

  /// The domain the authenticator hashes into its data.
  String rpId;

  /// The counter written into each signature, which a test may set back.
  int signCount = 0;

  /// The private key of the last passkey made.
  late ECPrivateKey _private;

  /// The identifier of the last passkey made.
  late Uint8List _credentialId;

  /// The user handle of the last passkey made.
  late List<int> _userHandle;

  /// The answer of `navigator.credentials.create` to [options], as
  /// `PublicKeyCredential.toJSON()` writes it.
  Map<String, Object?> create(Map<String, Object?> options) {
    final generator = ECKeyGenerator()
      ..init(
        ParametersWithRandom(
          ECKeyGeneratorParameters(ECCurve_secp256r1()),
          _random(),
        ),
      );
    final pair = generator.generateKeyPair();
    _private = pair.privateKey;
    final public = pair.publicKey;
    _credentialId = Uint8List.fromList(
      List.generate(16, (_) => Random.secure().nextInt(256)),
    );
    _userHandle = decodeBase64Url(
      (options['user']! as Map<String, Object?>)['id']! as String,
    );
    final key = encodeCbor({
      1: 2,
      3: -7,
      -1: 1,
      -2: _fixed(public.Q!.x!.toBigInteger()!),
      -3: _fixed(public.Q!.y!.toBigInteger()!),
    });
    final data = [
      ..._rpIdHash(),
      0x45,
      ..._count(),
      ...List.filled(16, 0),
      _credentialId.length >> 8,
      _credentialId.length & 0xff,
      ..._credentialId,
      ...key,
    ];
    final clientData = _clientData('webauthn.create', options['challenge']!);
    return {
      'id': encodeBase64Url(_credentialId),
      'rawId': encodeBase64Url(_credentialId),
      'type': 'public-key',
      'response': {
        'clientDataJSON': encodeBase64Url(clientData),
        'attestationObject': encodeBase64Url(
          encodeCbor({
            'fmt': 'none',
            'attStmt': <Object?, Object?>{},
            'authData': Uint8List.fromList(data),
          }),
        ),
      },
    };
  }

  /// The answer of `navigator.credentials.get` to [options], signed by the
  /// last passkey made, saying the user was verified unless [verified] is
  /// false.
  Map<String, Object?> get(
    Map<String, Object?> options, {
    bool verified = true,
  }) {
    final flags = verified ? 0x05 : 0x01;
    final data = [..._rpIdHash(), flags, ..._count()];
    final clientData = _clientData('webauthn.get', options['challenge']!);
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter<ECPrivateKey>(_private));
    final signature =
        signer.generateSignature(
              Uint8List.fromList([
                ...data,
                ...sha256.convert(clientData).bytes,
              ]),
            )
            as ECSignature;
    return {
      'id': encodeBase64Url(_credentialId),
      'rawId': encodeBase64Url(_credentialId),
      'type': 'public-key',
      'response': {
        'clientDataJSON': encodeBase64Url(clientData),
        'authenticatorData': encodeBase64Url(data),
        'signature': encodeBase64Url(_der(signature.r, signature.s)),
        'userHandle': encodeBase64Url(_userHandle),
      },
    };
  }

  /// The client data of [type] for [challenge] on [origin].
  List<int> _clientData(String type, Object challenge) => utf8.encode(
    jsonEncode({'type': type, 'challenge': challenge, 'origin': origin}),
  );

  /// The SHA-256 of [rpId].
  List<int> _rpIdHash() => sha256.convert(utf8.encode(rpId)).bytes;

  /// [signCount] in four bytes.
  List<int> _count() => [
    for (var shift = 24; shift >= 0; shift -= 8) (signCount >> shift) & 0xff,
  ];

  /// [value] in 32 big-endian bytes.
  static Uint8List _fixed(BigInt value) {
    final out = Uint8List(32);
    var rest = value;
    for (var index = 31; index >= 0; index--) {
      out[index] = (rest & BigInt.from(0xff)).toInt();
      rest >>= 8;
    }
    return out;
  }

  /// The DER `SEQUENCE` of the integers [r] and [s].
  static List<int> _der(BigInt r, BigInt s) {
    List<int> integer(BigInt value) {
      var bytes = _fixed(value).toList();
      while (bytes.length > 1 && bytes[0] == 0) {
        bytes = bytes.sublist(1);
      }
      if (bytes[0] & 0x80 != 0) bytes = [0, ...bytes];
      return [0x02, bytes.length, ...bytes];
    }

    final body = [...integer(r), ...integer(s)];
    return [0x30, body.length, ...body];
  }

  /// A random source for the key generator, seeded from the system.
  static SecureRandom _random() => FortunaRandom()
    ..seed(
      KeyParameter(
        Uint8List.fromList(
          List.generate(32, (_) => Random.secure().nextInt(256)),
        ),
      ),
    );
}
