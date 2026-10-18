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

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/digests.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:test/test.dart';

import '../../../support/auth_harness.dart';
import '../../../support/fake_apple.dart';
import '../../../support/fake_keys.dart';
import '../../../support/test_rsa.dart';

const _client = 'com.example.app';

void main() {
  final user = testRole('user');
  late FakeKeys keys;
  late FakeApple apple;

  setUp(() async {
    keys = await FakeKeys.start();
    apple = await FakeApple.start();
    AuthCapability.appleBase = apple.base;
    await openAuth(
      [user],
      settings: testSettings(
        appleClientIds: const {_client},
        appleSigning: AppleSigning(
          teamId: 'TEAM123456',
          keyId: 'KEY1234567',
          key: Es256PrivateKey.fromPem(testP256Pem),
        ),
      ),
    );
    AuthCapability.useProviderKeys('apple', keys.uri);
  });
  tearDown(() async {
    await closeAuth();
    await keys.close();
    await apple.close();
  });

  String appleToken(String subject, String nonce, {String? email}) =>
      signTestToken({
        'iss': 'https://appleid.apple.com',
        'aud': _client,
        'sub': subject,
        'email': ?email,
        'email_verified': email != null,
        'nonce': sha256Hex(nonce),
        'exp':
            DateTime.now()
                .add(const Duration(minutes: 30))
                .millisecondsSinceEpoch ~/
            1000,
      });

  Future<SignInResult> signIn(
    String subject, {
    String? code,
    String? redirectUri,
    String? email,
  }) async {
    final device = freshDevice();
    final nonce = await issuedNonce(user, device);
    apple.subject = subject;
    return asRequest(
      () => user.signIn.apple(
        appleToken(subject, nonce, email: email),
        nonce: nonce,
        code: code,
        redirectUri: redirectUri,
        device: device,
      ),
    );
  }

  Future<Credential?> credentialOf(String subject) => credentialTable
      .where(
        (o) => o
          ..provider.eq('apple')
          ..subject.eq(subject),
      )
      .one();

  Map<String, Object?> part(String token, int index) =>
      jsonDecode(utf8.decode(decodeBase64Url(token.split('.')[index])))
          as Map<String, Object?>;

  bool signedByProjectKey(String secret) {
    final parts = secret.split('.');
    return verifiesWithTestP256(
      utf8.encode('${parts[0]}.${parts[1]}'),
      decodeBase64Url(parts[2]),
    );
  }

  String freshSubject() => 'apple-${Identifier.next()}';

  test(
    'asks the authorization code once a key of Sign in with Apple is set',
    () async {
      final result = await signIn(freshSubject());
      expect((result as SignInRefused).reason, SignInRefusal.invalidInput);
      expect(apple.calls, isEmpty);
    },
  );

  test('trades the code with a client secret the project key signs', () async {
    final subject = freshSubject();
    final result = await signIn(subject, code: 'code-1');
    expect((result as SignedIn).created, isTrue);
    final form = apple.callsTo('token').single;
    expect(
      (form['client_id'], form['code'], form['grant_type']),
      (_client, 'code-1', 'authorization_code'),
    );
    expect(form.containsKey('redirect_uri'), isFalse);
    final secret = form['client_secret']!;
    expect(part(secret, 0), {'alg': 'ES256', 'kid': 'KEY1234567'});
    final claims = part(secret, 1);
    expect(
      (claims['iss'], claims['sub'], claims['aud']),
      ('TEAM123456', _client, 'https://appleid.apple.com'),
    );
    expect((claims['exp']! as int) - (claims['iat']! as int), 300);
    expect(signedByProjectKey(secret), isTrue);
  });

  test('keeps the refresh token sealed, never in clear', () async {
    final subject = freshSubject();
    await signIn(subject, code: 'code-2');
    final stored = (await credentialOf(subject))?.secret;
    expect(stored, isNotNull);
    expect(stored, isNot(contains(FakeApple.refreshTokenOf('code-2'))));
  });

  test('passes the redirect address of a sign-in on the web', () async {
    await signIn(
      freshSubject(),
      code: 'code-3',
      redirectUri: 'https://app.example.com/apple',
    );
    expect(
      apple.callsTo('token').single['redirect_uri'],
      'https://app.example.com/apple',
    );
  });

  test('refuses a code Apple refuses, creating nothing', () async {
    apple.tokenStatus = 400;
    final subject = freshSubject();
    final result = await signIn(subject, code: 'spent');
    expect((result as SignInRefused).reason, SignInRefusal.invalidCredentials);
    expect(await credentialOf(subject), isNull);
  });

  test('answers that Apple is unavailable when it cannot serve', () async {
    apple.tokenStatus = 503;
    final result = await signIn(freshSubject(), code: 'code-4');
    expect((result as SignInRefused).reason, SignInRefusal.providerUnavailable);
  });

  test('refuses and revokes a code issued for another person', () async {
    final subject = freshSubject();
    final device = freshDevice();
    final nonce = await issuedNonce(user, device);
    final result = await asRequest(() {
      apple.subject = 'someone-else';
      return user.signIn.apple(
        appleToken(subject, nonce),
        nonce: nonce,
        code: 'stolen',
        device: device,
      );
    });
    expect((result as SignInRefused).reason, SignInRefusal.invalidCredentials);
    expect(await credentialOf(subject), isNull);
    expect(
      apple.callsTo('revoke').single['token'],
      FakeApple.refreshTokenOf('stolen'),
    );
  });

  test('revokes the token of a sign-in refused after the trade', () async {
    final email = freshEmail();
    await asRequest(
      () => user.signUp.password(
        email: email,
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    final result = await signIn(freshSubject(), code: 'code-5', email: email);
    expect((result as SignInRefused).reason, SignInRefusal.invalidCredentials);
    expect(
      apple.callsTo('revoke').single['token'],
      FakeApple.refreshTokenOf('code-5'),
    );
  });

  test(
    'revokes the authorization at Apple when the account is deleted',
    () async {
      final subject = freshSubject();
      final signedIn = await signIn(subject, code: 'code-6') as SignedIn;
      expect(
        await asRequest(
          () => AuthCapability.deleteAccount(signedIn.session.accountId),
        ),
        isTrue,
      );
      final form = apple.callsTo('revoke').single;
      expect(
        (form['client_id'], form['token'], form['token_type_hint']),
        (_client, FakeApple.refreshTokenOf('code-6'), 'refresh_token'),
      );
      expect(signedByProjectKey(form['client_secret']!), isTrue);
    },
  );

  test('revokes the token of the latest sign-in', () async {
    final subject = freshSubject();
    await signIn(subject, code: 'first');
    final latest = await signIn(subject, code: 'second') as SignedIn;
    await asRequest(
      () => AuthCapability.deleteAccount(latest.session.accountId),
    );
    expect(
      apple.callsTo('revoke').single['token'],
      FakeApple.refreshTokenOf('second'),
    );
  });

  test('deletes the account even when Apple does not revoke', () async {
    apple.revokeStatus = 500;
    final signedIn = await signIn(freshSubject(), code: 'code-7') as SignedIn;
    final accountId = signedIn.session.accountId;
    expect(
      await asRequest(() => AuthCapability.deleteAccount(accountId)),
      isTrue,
    );
    expect(await accountTable.find(accountId), isNull);
    expect(apple.callsTo('revoke'), hasLength(1));
  });
}
