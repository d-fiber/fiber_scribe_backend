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

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:test/test.dart';

import '../../support/auth_harness.dart';
import '../../support/fake_keys.dart';
import '../../support/test_rsa.dart';

String _tamperedSignature(String token) {
  final at = token.length - 10;
  return token.replaceRange(at, at + 1, token[at] == 'A' ? 'B' : 'A');
}

void main() {
  final user = testRole('user');
  final admin = testRole('admin');
  late FakeKeys keys;

  setUp(() async {
    keys = await FakeKeys.start();
    await openAuth(
      [user, admin],
      settings: testSettings(googleClientIds: const {'client-1'}),
    );
    AuthCapability.useProviderKeys('google', keys.uri);
  });
  tearDown(() async {
    Clock.reset();
    await closeAuth();
    await keys.close();
  });

  String googleToken(
    String subject,
    String nonce, {
    String? email,
    bool verified = true,
  }) => signTestToken({
    'iss': 'https://accounts.google.com',
    'aud': 'client-1',
    'sub': subject,
    'email': ?email,
    'email_verified': verified,
    'nonce': nonce,
    'exp':
        DateTime.now()
            .add(const Duration(minutes: 30))
            .millisecondsSinceEpoch ~/
        1000,
  });

  Future<SignInResult> google(
    AuthClient role,
    String subject, {
    String? email,
    bool verified = true,
  }) async {
    final device = freshDevice();
    final nonce = await issuedNonce(role, device);
    return asRequest(
      () => role.signIn.google(
        googleToken(subject, nonce, email: email, verified: verified),
        nonce: nonce,
        device: device,
      ),
    );
  }

  test(
    'creates the account of a new person, then signs the same person in',
    () async {
      final email = freshEmail();
      final subject = 'google-${Identifier.next()}';
      final first = await google(user, subject, email: email);
      expect((first as SignedIn).created, isTrue);
      final account = await accountTable.find(first.session.accountId);
      expect((account?.email, account?.emailVerifiedAt != null), (email, true));
      final again = await google(user, subject, email: email);
      expect(
        ((again as SignedIn).created, again.session.accountId),
        (false, first.session.accountId),
      );
    },
  );

  test('opens one account per role for the same person', () async {
    final email = freshEmail();
    final subject = 'google-${Identifier.next()}';
    final asUser = await google(user, subject, email: email);
    final asAdmin = await google(admin, subject, email: email);
    expect((asAdmin as SignedIn).created, isTrue);
    expect(
      asAdmin.session.accountId,
      isNot((asUser as SignedIn).session.accountId),
    );
  });

  test('links a person to the account holding a proven email', () async {
    final email = freshEmail();
    final signedUp =
        (await asRequest(
                  () => user.signUp.password(
                    email: email,
                    password: 'a good password',
                    device: freshDevice(),
                  ),
                )
                as SignedIn)
            .session;
    await AuthCapability.verifyEmail(sentMails().single.secret);
    final result = await google(
      user,
      'google-${Identifier.next()}',
      email: email,
    );
    expect((result as SignedIn).session.accountId, signedUp.accountId);
  });

  test('refuses to link an account whose email was never proven', () async {
    final email = freshEmail();
    await asRequest(
      () => user.signUp.password(
        email: email,
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    final result = await google(
      user,
      'google-${Identifier.next()}',
      email: email,
    );
    expect((result as SignInRefused).reason, SignInRefusal.invalidCredentials);
  });

  test(
    'never links a proven email the provider did not verify, nor keeps it',
    () async {
      final email = freshEmail();
      final signedUp =
          (await asRequest(
                    () => user.signUp.password(
                      email: email,
                      password: 'a good password',
                      device: freshDevice(),
                    ),
                  )
                  as SignedIn)
              .session;
      await AuthCapability.verifyEmail(sentMails().single.secret);
      final result = await google(
        user,
        'google-${Identifier.next()}',
        email: email,
        verified: false,
      );
      final created = (result as SignedIn).session.accountId;
      expect(created, isNot(signedUp.accountId));
      expect(
        (await accountTable.find(created))?.email,
        isNull,
        reason: 'an address the provider did not verify proves nothing',
      );
    },
  );

  test('refuses a token signed by anyone but the provider', () async {
    final device = freshDevice();
    final nonce = await issuedNonce(user, device);
    final token = googleToken('google-x', nonce, email: freshEmail());
    final parts = token.split('.');
    final result = await asRequest(
      () => user.signIn.google(
        '${parts[0]}.${parts[1]}.${parts[2].substring(1)}A',
        nonce: nonce,
        device: device,
      ),
    );
    expect((result as SignInRefused).reason, SignInRefusal.invalidCredentials);
    expect(
      await accountTable.where((o) => o.role.eq('user')).limit(10).get(),
      isEmpty,
    );
  });

  test('never opens a provider the project has no client for', () async {
    final device = freshDevice();
    final nonce = await issuedNonce(user, device);
    final apple = await asRequest(
      () => user.signIn.apple(
        googleToken('x', nonce),
        nonce: nonce,
        device: device,
      ),
    );
    expect((apple as SignInRefused).reason, SignInRefusal.invalidCredentials);
  });

  test('refuses a token copied without the nonce of its sign-in', () async {
    final device = freshDevice();
    final nonce = await issuedNonce(user, device);
    final other = await issuedNonce(user, freshDevice());
    final result = await asRequest(
      () => user.signIn.google(
        googleToken('google-${Identifier.next()}', nonce, email: freshEmail()),
        nonce: other,
        device: device,
      ),
    );
    expect((result as SignInRefused).reason, SignInRefusal.invalidCredentials);
  });

  test('issues a nonce of 43 characters, new at each call', () async {
    final device = freshDevice();
    final first = await issuedNonce(user, device);
    final second = await issuedNonce(user, device);
    expect((first.length, second.length), (43, 43));
    expect(first, isNot(second));
  });

  test('refuses the same token and nonce presented a second time', () async {
    final device = freshDevice();
    final nonce = await issuedNonce(user, device);
    final token = googleToken('google-${Identifier.next()}', nonce);
    final first = await asRequest(
      () => user.signIn.google(token, nonce: nonce, device: device),
    );
    final replay = await asRequest(
      () => user.signIn.google(token, nonce: nonce, device: device),
    );
    expect(first, isA<SignedIn>());
    expect((replay as SignInRefused).reason, SignInRefusal.invalidCredentials);
  });

  test('opens one session when the same pair arrives twice at once', () async {
    final device = freshDevice();
    final nonce = await issuedNonce(user, device);
    final token = googleToken('google-${Identifier.next()}', nonce);
    final results = await Future.wait([
      for (var attempt = 0; attempt < 2; attempt++)
        asRequest(
          () => user.signIn.google(token, nonce: nonce, device: device),
        ),
    ]);
    expect(results.whereType<SignedIn>(), hasLength(1));
  });

  test('refuses a nonce the client drew itself', () async {
    const drawn = 'a-nonce-the-client-drew-once';
    final result = await asRequest(
      () => user.signIn.google(
        googleToken('google-${Identifier.next()}', drawn),
        nonce: drawn,
        device: freshDevice(),
      ),
    );
    expect((result as SignInRefused).reason, SignInRefusal.invalidCredentials);
  });

  test('refuses a nonce issued to another device', () async {
    final nonce = await issuedNonce(user, freshDevice());
    final result = await asRequest(
      () => user.signIn.google(
        googleToken('google-${Identifier.next()}', nonce),
        nonce: nonce,
        device: freshDevice(),
      ),
    );
    expect((result as SignInRefused).reason, SignInRefusal.invalidCredentials);
  });

  test('refuses a nonce issued for another role', () async {
    final device = freshDevice();
    final nonce = await issuedNonce(admin, device);
    final result = await asRequest(
      () => user.signIn.google(
        googleToken('google-${Identifier.next()}', nonce),
        nonce: nonce,
        device: device,
      ),
    );
    expect((result as SignInRefused).reason, SignInRefusal.invalidCredentials);
  });

  test('refuses a nonce past its ten minutes', () async {
    final device = freshDevice();
    final nonce = await issuedNonce(user, device);
    final later = DateTime.now().toUtc().add(const Duration(minutes: 11));
    Clock.use(() => later);
    final result = await asRequest(
      () => user.signIn.google(
        googleToken('google-${Identifier.next()}', nonce),
        nonce: nonce,
        device: device,
      ),
    );
    expect((result as SignInRefused).reason, SignInRefusal.invalidCredentials);
  });

  test('keeps the nonce when the token does not verify', () async {
    final device = freshDevice();
    final nonce = await issuedNonce(user, device);
    final token = googleToken('google-${Identifier.next()}', nonce);
    final forged = await asRequest(
      () => user.signIn.google(
        _tamperedSignature(token),
        nonce: nonce,
        device: device,
      ),
    );
    final genuine = await asRequest(
      () => user.signIn.google(token, nonce: nonce, device: device),
    );
    expect((forged as SignInRefused).reason, SignInRefusal.invalidCredentials);
    expect(genuine, isA<SignedIn>());
  });

  test(
    'answers that the provider is unavailable when its keys are out of reach',
    () async {
      await closeAuth();
      await openAuth(
        [user],
        settings: testSettings(googleClientIds: const {'client-1'}),
      );
      AuthCapability.useProviderKeys(
        'google',
        Uri.parse('http://127.0.0.1:9/keys'),
      );
      final result = await google(user, 'google-${Identifier.next()}');
      expect(
        (result as SignInRefused).reason,
        SignInRefusal.providerUnavailable,
      );
    },
  );
}
