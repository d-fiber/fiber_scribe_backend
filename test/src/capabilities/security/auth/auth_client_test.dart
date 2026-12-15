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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/message/mail/auth_emails.dart';
import 'package:test/test.dart';

import 'support/auth_harness.dart';

void main() {
  test('takes a name of 2 to 32 lowercase letters, digits or dashes', () {
    expect(AuthClientBuilder('user').name, 'user');
    expect(AuthClientBuilder('back-office').name, 'back-office');
    for (final name in ['u', 'User', '1user', 'a' * 33, 'super_admin']) {
      expect(
        () => AuthClientBuilder(name),
        throwsArgumentError,
        reason: name,
      );
    }
  });

  test('refuses a setting given twice', () {
    final role = AuthClientBuilder('user')
      ..admits((account) async => const Admitted())
      ..trustNewDevices()
      ..emails(signInCode: signInCodeEmail);
    expect(
      () => role.admits((account) async => const Admitted()),
      throwsA(isA<DuplicateDeclarationError>()),
    );
    expect(role.trustNewDevices, throwsA(isA<DuplicateDeclarationError>()));
    expect(
      () => role.emails(passwordReset: passwordResetEmail),
      throwsA(isA<DuplicateDeclarationError>()),
    );
  });

  test('names each OpenID Connect provider once, by a valid name', () {
    final role = AuthClientBuilder('staff')
      ..openId('keycloak')
      ..openId('azure-ad');
    expect(role.openIdProviders, {'keycloak', 'azure-ad'});
    expect(
      () => role.openId('keycloak'),
      throwsA(isA<DuplicateDeclarationError>()),
    );
    for (final name in ['', 'K', 'Keycloak', 'key_cloak', '1cloak']) {
      expect(() => role.openId(name), throwsArgumentError, reason: name);
    }
  });

  test('admits everyone and challenges new devices by default', () async {
    final role = AuthClientBuilder('user');
    final account = Account(
      id: AccountId(Identifier.next()),
      role: 'user',
      createdAt: Clock.now(),
    );
    expect(await role.admission(account), isA<Admitted>());
    expect(role.challengesNewDevices, isTrue);
    expect(role.emailOf(TokenPurpose.signIn), same(signInCodeEmail));
    expect(
      role.emailOf(TokenPurpose.emailVerification),
      same(emailVerificationEmail),
    );
  });

  test("writes with the templates the role gives, scribe's for the rest", () {
    final reworded = SmtpClientBuilder<AuthMail>('reworded-reset')
      ..subject((mail) => 'Nouveau mot de passe')
      ..text((mail) => '${mail.link}');
    final role = AuthClientBuilder('user')..emails(passwordReset: reworded);
    expect(role.emailOf(TokenPurpose.passwordReset), same(reworded));
    expect(role.emailOf(TokenPurpose.signIn), same(signInCodeEmail));
  });

  group('once open', () {
    final role = testRole('sealed');

    setUp(() => openAuth([role]));
    tearDown(closeAuth);

    test('refuses a setting', () {
      expect(
        () => (role as AuthClientBuilder).trustNewDevices(),
        throwsStateError,
      );
    });

    test('refuses a role whose OpenID Connect provider has no issuer', () {
      expect(
        () => AuthCapability.open(
          testSettings(),
          roles: [AuthClientBuilder('staff')..openId('azure-ad')],
        ),
        throwsA(
          isA<ConfigurationError>().having(
            (error) => error.toString(),
            'message',
            contains('OPENID_AZURE_AD_ISSUER'),
          ),
        ),
      );
    });

    test('refuses two roles of one name', () {
      expect(
        () => AuthCapability.open(
          testSettings(),
          roles: [testRole('twin'), testRole('twin')],
        ),
        throwsA(isA<DuplicateDeclarationError>()),
      );
    });
  });
}
