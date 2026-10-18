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

import 'package:crypto/crypto.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/encoding/cbor.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/encoding/cose_key.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/webauthn/webauthn.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:test/test.dart';

import '../../../support/virtual_authenticator.dart';

final _webauthn = WebAuthn(
  rpId: 'app.example.com',
  origins: const {'https://app.example.com'},
);

const _options = {
  'challenge': 'Y2hhbGxlbmdl',
  'user': {'id': 'YWNjb3VudA'},
};

Map<String, Object?> _response(Map<String, Object?> credential) =>
    credential['response']! as Map<String, Object?>;

Uint8List _field(Map<String, Object?> credential, String name) =>
    decodeBase64Url(_response(credential)[name]! as String);

void main() {
  test('reads the CBOR WebAuthn writes', () {
    final bytes = encodeCbor({
      'fmt': 'none',
      1: -7,
      'list': [true, false, null, 1000000],
      'bytes': Uint8List.fromList([1, 2, 3]),
    });
    expect(Cbor.decode(bytes).$1, {
      'fmt': 'none',
      1: -7,
      'list': [true, false, null, 1000000],
      'bytes': [1, 2, 3],
    });
  });

  test('refuses CBOR that is cut, too deep, tagged or doubled', () {
    Object? nested = 1;
    for (var depth = 0; depth < 12; depth++) {
      nested = [nested];
    }
    for (final bytes in [
      [0x58, 0x05, 1, 2],
      encodeCbor(nested),
      [0xc0, 0x01],
      [0x9f, 0xff],
      [0xa2, 0x01, 0x01, 0x01, 0x02],
      [0xfb, 0, 0, 0, 0, 0, 0, 0, 0],
    ]) {
      expect(() => Cbor.decode(bytes), throwsFormatException, reason: '$bytes');
    }
  });

  test('checks a signature of a passkey, and nothing else', () {
    final authenticator = VirtualAuthenticator();
    final created = authenticator.create(_options);
    final data = _webauthn.authenticatorData(
      _webauthn.attestedData(_field(created, 'attestationObject'))!,
    );
    final key = data!.key!;
    expect(key, isA<Es256Key>());
    final assertion = authenticator.get(_options);
    final signed = [
      ..._field(assertion, 'authenticatorData'),
      ...sha256.convert(_field(assertion, 'clientDataJSON')).bytes,
    ];
    final signature = _field(assertion, 'signature');
    expect(key.verifies(signed, signature), isTrue);
    expect(key.verifies([...signed, 0], signature), isFalse);
    expect(
      key.verifies(signed, Uint8List.fromList([...signature]..[10] ^= 1)),
      isFalse,
    );
  });

  test('refuses a point off the curve', () {
    final x = Uint8List(32)..[31] = 1;
    final y = Uint8List(32)..[31] = 2;
    expect(
      CoseKey.parse(encodeCbor({1: 2, 3: -7, -1: 1, -2: x, -3: y})),
      isNull,
    );
  });

  test('refuses the client data of another origin, type, or frame', () {
    String? challenge(Map<String, Object?> data) =>
        _webauthn.challengeOf(utf8.encode(jsonEncode(data)), 'webauthn.get');
    const good = {
      'type': 'webauthn.get',
      'challenge': 'abc',
      'origin': 'https://app.example.com',
    };
    expect(challenge(good), 'abc');
    expect(
      challenge({...good, 'origin': 'https://app.example.com.evil'}),
      isNull,
    );
    expect(challenge({...good, 'type': 'webauthn.create'}), isNull);
    expect(challenge({...good, 'crossOrigin': true}), isNull);
  });

  test(
    'refuses authenticator data of another site, or without a verified user',
    () {
      final authenticator = VirtualAuthenticator()..create(_options);
      expect(
        _webauthn.authenticatorData(
          _field(authenticator.get(_options), 'authenticatorData'),
        ),
        isNotNull,
      );
      expect(
        _webauthn.authenticatorData(
          _field(
            authenticator.get(_options, verified: false),
            'authenticatorData',
          ),
        ),
        isNull,
      );
      authenticator.rpId = 'evil.example.com';
      expect(
        _webauthn.authenticatorData(
          _field(authenticator.get(_options), 'authenticatorData'),
        ),
        isNull,
      );
    },
  );
}
