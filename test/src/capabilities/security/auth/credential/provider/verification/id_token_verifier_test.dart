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
import 'package:fiber_scribe_backend/src/capabilities/security/auth/credential/provider/verified_identity.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../support/fake_keys.dart';
import '../../../support/test_rsa.dart';

const _nonce = 'a-nonce-the-client-drew-once';

void main() {
  late FixedClock clock;
  late FakeKeys keys;
  late IdTokenVerifier verifier;

  setUp(() async {
    clock = FixedClock(DateTime.utc(2026, 10, 1, 12));
    Clock.use(clock.now);
    keys = await FakeKeys.start();
    verifier = IdTokenVerifier(
      IdentityProvider.google.withKeys(keys.uri),
      audiences: const {'client-1'},
    );
  });
  tearDown(() async {
    verifier.close();
    await keys.close();
    Clock.reset();
  });

  Map<String, Object?> claims({
    String audience = 'client-1',
    String issuer = 'https://accounts.google.com',
    Duration life = const Duration(minutes: 30),
  }) => {
    'iss': issuer,
    'aud': audience,
    'sub': 'google-123',
    'email': 'Ada@Example.com',
    'email_verified': true,
    'nonce': _nonce,
    'exp': clock.now().add(life).millisecondsSinceEpoch ~/ 1000,
  };

  test('accepts a token signed by the provider, for this project', () async {
    final identity = await verifier.verify(
      signTestToken(claims()),
      nonce: _nonce,
    );
    expect(identity?.subject, 'google-123');
    expect(identity?.email, 'Ada@Example.com');
    expect(identity?.emailVerified, isTrue);
  });

  test(
    'refuses a token meant for another project, issuer, or already expired',
    () async {
      expect(
        await verifier.verify(
          signTestToken(claims(audience: 'client-2')),
          nonce: _nonce,
        ),
        isNull,
      );
      expect(
        await verifier.verify(
          signTestToken(claims(issuer: 'https://evil.example')),
          nonce: _nonce,
        ),
        isNull,
      );
      expect(
        await verifier.verify(
          signTestToken(claims(life: const Duration(minutes: -2))),
          nonce: _nonce,
        ),
        isNull,
      );
    },
  );

  test('refuses a token whose payload was changed after signing', () async {
    final parts = signTestToken(claims()).split('.');
    final forged = signTestToken({
      ...claims(),
      'sub': 'someone-else',
    }).split('.');
    expect(
      await verifier.verify(
        '${parts[0]}.${forged[1]}.${parts[2]}',
        nonce: _nonce,
      ),
      isNull,
    );
  });

  test('refuses a token announcing another algorithm', () async {
    final parts = signTestToken(claims()).split('.');
    expect(
      await verifier.verify(
        'eyJhbGciOiJub25lIiwia2lkIjoidGVzdC1rZXkifQ.${parts[1]}.',
        nonce: _nonce,
      ),
      isNull,
    );
  });

  test(
    'fetches the keys once, and again at most once a minute for an unknown key',
    () async {
      await verifier.verify(signTestToken(claims()), nonce: _nonce);
      await verifier.verify(signTestToken(claims()), nonce: _nonce);
      expect(keys.fetches, 1);
      final unknown = signTestToken(claims(), keyId: 'unknown');
      expect(await verifier.verify(unknown, nonce: _nonce), isNull);
      expect(
        keys.fetches,
        1,
        reason: 'a fetch happened less than a minute ago',
      );
      clock.advance(const Duration(seconds: 61));
      expect(await verifier.verify(unknown, nonce: _nonce), isNull);
      expect(await verifier.verify(unknown, nonce: _nonce), isNull);
      expect(keys.fetches, 2);
    },
  );

  test('refuses a token issued for another nonce, or without one', () async {
    expect(
      await verifier.verify(
        signTestToken(claims()),
        nonce: 'another-nonce-of-the-client',
      ),
      isNull,
    );
    expect(
      await verifier.verify(
        signTestToken({...claims()}..remove('nonce')),
        nonce: _nonce,
      ),
      isNull,
    );
    expect(
      await verifier.verify(signTestToken(claims()), nonce: 'short'),
      isNull,
    );
  });

  test('accepts the SHA-256 of the nonce, as Apple carries it', () async {
    final hashed = signTestToken({
      ...claims(),
      'nonce': sha256.convert(utf8.encode(_nonce)).toString(),
    });
    expect(await verifier.verify(hashed, nonce: _nonce), isNotNull);
  });

  test('reads a list of audiences, with its authorised party', () async {
    Future<VerifiedIdentity?> verify(Object audience, {String? party}) => verifier.verify(
      signTestToken({...claims(), 'aud': audience, 'azp': ?party}),
      nonce: _nonce,
    );
    expect(await verify(['client-1']), isNotNull);
    expect(await verify(['client-1', 'other'], party: 'client-1'), isNotNull);
    expect(await verify(['client-1', 'other'], party: 'other'), isNull);
    expect(await verify(['other']), isNull);
  });

  test('refuses a token issued in the future', () async {
    final later = clock.now().add(const Duration(minutes: 5));
    expect(
      await verifier.verify(
        signTestToken({
          ...claims(),
          'iat': later.millisecondsSinceEpoch ~/ 1000,
        }),
        nonce: _nonce,
      ),
      isNull,
    );
  });

  test('fetches the keys once for requests that need them together', () async {
    await Future.wait([
      for (var request = 0; request < 5; request++) verifier.verify(signTestToken(claims()), nonce: _nonce),
    ]);
    expect(keys.fetches, 1);
  });
}
