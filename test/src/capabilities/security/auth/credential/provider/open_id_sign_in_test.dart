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
import '../../support/fake_open_id.dart';

void main() {
  final staff = AuthClientBuilder('staff')..openId('keycloak');
  final user = testRole('user');
  late FakeOpenId provider;
  final events = <AccountEvent>[];

  setUp(() async {
    provider = await FakeOpenId.start();
    await openAuth(
      [staff, user],
      settings: testSettings(
        openIdProviders: {
          'keycloak': OpenIdSettings(
            issuer: provider.realIssuer,
            clientIds: const {'back-office'},
          ),
        },
      ),
    );
    events.clear();
    AuthCapability.onAccountCreated((event) async => events.add(event));
  });
  tearDown(() async {
    await closeAuth();
    await provider.close();
  });

  String token(String subject, String nonce, {String? email}) =>
      signEs256Token({
        'iss': provider.realIssuer,
        'aud': 'back-office',
        'sub': subject,
        'email': ?email,
        'email_verified': email != null,
        'nonce': nonce,
        'exp':
            DateTime.now()
                .add(const Duration(minutes: 5))
                .millisecondsSinceEpoch ~/
            1000,
      });

  Future<SignInResult> signIn(
    AuthClient role,
    String subject, {
    String? email,
  }) async {
    final device = freshDevice();
    final nonce = await issuedNonce(role, device);
    return asRequest(
      () => role.signIn.openId(
        'keycloak',
        token(subject, nonce, email: email),
        nonce: nonce,
        device: device,
      ),
    );
  }

  test('creates the account of a new person, then signs them in', () async {
    final subject = 'staff-${Identifier.next()}';
    final email = freshEmail();
    final first = await signIn(staff, subject, email: email);
    expect((first as SignedIn).created, isTrue);
    final again = await signIn(staff, subject, email: email);
    expect(
      ((again as SignedIn).created, again.session.accountId),
      (false, first.session.accountId),
    );
    final credential = await credentialTable
        .where((o) => o.accountId.eq(first.session.accountId))
        .one();
    expect(
      (credential?.provider, credential?.subject),
      ('openid:keycloak', subject),
    );
    expect(events.single.method, 'openid:keycloak');
  });

  test('refuses the provider in a role that does not name it', () async {
    final result = await signIn(user, 'staff-${Identifier.next()}');
    expect((result as SignInRefused).reason, SignInRefusal.invalidCredentials);
    expect(provider.discoveries, 0);
  });

  test('refuses the same token and nonce presented a second time', () async {
    final device = freshDevice();
    final nonce = await issuedNonce(staff, device);
    final signed = token('staff-${Identifier.next()}', nonce);
    Future<SignInResult> present() => asRequest(
      () => staff.signIn.openId(
        'keycloak',
        signed,
        nonce: nonce,
        device: device,
      ),
    );
    expect(await present(), isA<SignedIn>());
    expect(
      ((await present()) as SignInRefused).reason,
      SignInRefusal.invalidCredentials,
    );
  });

  test(
    'answers that the provider is unavailable when it cannot be discovered',
    () async {
      provider.issuer = 'https://evil.example/realms/staff';
      final result = await signIn(staff, 'staff-${Identifier.next()}');
      expect(
        (result as SignInRefused).reason,
        SignInRefusal.providerUnavailable,
      );
    },
  );
}
