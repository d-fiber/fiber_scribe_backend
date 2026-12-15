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

import 'package:crypto/crypto.dart';
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/credential/provider/identity_provider.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/credential/provider/verification/id_token_verifier.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../support/fake_open_id.dart';
import '../../../support/test_rsa.dart';

const _nonce = 'a-nonce-the-server-issued-once';

void main() {
  late FixedClock clock;
  late FakeOpenId provider;
  late IdTokenVerifier verifier;

  setUp(() async {
    clock = FixedClock(DateTime.utc(2026, 10, 1, 12));
    Clock.use(clock.now);
    provider = await FakeOpenId.start();
    verifier = IdTokenVerifier(
      IdentityProvider.openId('keycloak', provider.realIssuer),
      audiences: const {'back-office'},
    );
  });
  tearDown(() async {
    verifier.close();
    await provider.close();
    Clock.reset();
  });

  Map<String, Object?> claims({String? issuer}) => {
    'iss': issuer ?? provider.realIssuer,
    'aud': 'back-office',
    'sub': 'staff-42',
    'email': 'ada@example.com',
    'email_verified': true,
    'nonce': _nonce,
    'exp': clock.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch ~/ 1000,
  };

  String unsigned(Map<String, Object?> header, String signature) =>
      '${encodeBase64Url(utf8.encode(jsonEncode(header)))}.'
      '${encodeBase64Url(utf8.encode(jsonEncode(claims())))}.$signature';

  test('accepts RS256 and ES256 tokens of the keys it discovered', () async {
    final rsa = await verifier.verify(
      signTestToken(claims(), keyId: openIdRsaKey),
      nonce: _nonce,
    );
    final ec = await verifier.verify(signEs256Token(claims()), nonce: _nonce);
    expect((rsa?.subject, ec?.subject), ('staff-42', 'staff-42'));
    expect(rsa?.provider.name, 'openid:keycloak');
    expect((provider.discoveries, provider.keyFetches), (1, 1));
  });

  test('refuses a token with no algorithm or an HMAC one', () async {
    final none = unsigned({'alg': 'none', 'kid': openIdRsaKey}, '');
    final input = none.substring(0, none.length - 1);
    final modulus = decodeBase64Url(testJwk(openIdRsaKey)['n']! as String);
    final hmac = Hmac(sha256, modulus).convert(utf8.encode(input)).bytes;
    final confused = unsigned({
      'alg': 'HS256',
      'kid': openIdRsaKey,
    }, encodeBase64Url(hmac));
    expect(await verifier.verify(none, nonce: _nonce), isNull);
    expect(await verifier.verify(confused, nonce: _nonce), isNull);
  });

  test('refuses a header that names a critical extension', () async {
    final token = signEs256Token(
      claims(),
      header: const {
        'alg': 'ES256',
        'kid': openIdEcKey,
        'crit': ['b64'],
        'b64': false,
      },
    );
    expect(await verifier.verify(token, nonce: _nonce), isNull);
  });

  test('never checks a signature with a key of another algorithm', () async {
    final ecUnderRsa = signEs256Token(
      claims(),
      header: const {'alg': 'ES256', 'kid': openIdRsaKey},
    );
    final rsaUnderEc = signTestToken(claims(), keyId: openIdEcKey);
    expect(await verifier.verify(ecUnderRsa, nonce: _nonce), isNull);
    expect(await verifier.verify(rsaUnderEc, nonce: _nonce), isNull);
  });

  test('refuses a token that names the issuer otherwise', () async {
    final token = signEs256Token(claims(issuer: '${provider.realIssuer}/'));
    expect(await verifier.verify(token, nonce: _nonce), isNull);
  });

  test('keeps only the algorithms the discovery announces', () async {
    provider.algorithms = const ['RS256', 'HS256'];
    expect(
      await verifier.verify(signEs256Token(claims()), nonce: _nonce),
      isNull,
    );
    expect(
      await verifier.verify(
        signTestToken(claims(), keyId: openIdRsaKey),
        nonce: _nonce,
      ),
      isNotNull,
    );
  });

  test(
    'leaves out a key made for encryption or for another algorithm',
    () async {
      provider.keys = [
        {...testJwk(openIdRsaKey), 'use': 'enc'},
        {...testEcJwk(openIdEcKey), 'alg': 'ES384'},
      ];
      expect(
        await verifier.verify(
          signTestToken(claims(), keyId: openIdRsaKey),
          nonce: _nonce,
        ),
        isNull,
      );
      expect(
        await verifier.verify(signEs256Token(claims()), nonce: _nonce),
        isNull,
      );
    },
  );

  test('finds a key the provider rotated in, a minute later at most', () async {
    provider.keys = [testJwk(openIdRsaKey)];
    expect(
      await verifier.verify(
        signTestToken(claims(), keyId: openIdRsaKey),
        nonce: _nonce,
      ),
      isNotNull,
    );
    provider.keys = [testEcJwk(openIdEcKey)];
    expect(
      await verifier.verify(signEs256Token(claims()), nonce: _nonce),
      isNull,
      reason: 'the keys were fetched less than a minute ago',
    );
    clock.advance(const Duration(seconds: 61));
    expect(
      await verifier.verify(signEs256Token(claims()), nonce: _nonce),
      isNotNull,
    );
    expect(provider.keyFetches, 2);
  });

  test('answers out of reach for a discovery of another issuer', () async {
    provider.issuer = 'https://evil.example/realms/staff';
    await expectLater(
      verifier.verify(signEs256Token(claims()), nonce: _nonce),
      throwsA(isA<CloudUnavailable>()),
    );
    expect(provider.keyFetches, 0);
  });

  test('answers out of reach for keys served over plain http', () async {
    provider.jwksUri = 'http://keys.example/realms/staff/keys';
    await expectLater(
      verifier.verify(signEs256Token(claims()), nonce: _nonce),
      throwsA(isA<CloudUnavailable>()),
    );
  });

  test(
    'answers out of reach for a discovery with no usable algorithm',
    () async {
      provider.algorithms = const ['HS256', 'none'];
      await expectLater(
        verifier.verify(signEs256Token(claims()), nonce: _nonce),
        throwsA(isA<CloudUnavailable>()),
      );
    },
  );

  test('answers out of reach for an issuer with no discovery', () async {
    final lost = IdTokenVerifier(
      IdentityProvider.openId('lost', '${provider.realIssuer}-gone'),
      audiences: const {'back-office'},
    );
    addTearDown(lost.close);
    await expectLater(
      lost.verify(signEs256Token(claims()), nonce: _nonce),
      throwsA(isA<CloudUnavailable>()),
    );
  });

  test(
    'answers out of reach again within the minute after the keys failed to come',
    () async {
      final lost = IdTokenVerifier(
        IdentityProvider.openId('lost', '${provider.realIssuer}-gone'),
        audiences: const {'back-office'},
      );
      addTearDown(lost.close);
      await expectLater(
        lost.verify(signEs256Token(claims()), nonce: _nonce),
        throwsA(isA<CloudUnavailable>()),
      );
      await expectLater(
        lost.verify(signEs256Token(claims()), nonce: _nonce),
        throwsA(isA<CloudUnavailable>()),
        reason: 'a provider out of reach is not a wrong token',
      );
    },
  );
}
