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
import 'package:test/test.dart';

import 'support/fake_apple.dart';

const _session = 'a-session-secret-of-at-least-32-characters';
const _token = 'a-token-secret-of-at-least-32-characters!!';

Matcher _naming(String variable) => isA<ConfigurationError>().having(
  (error) => error.toString(),
  'message',
  allOf(contains(variable), isNot(contains('short'))),
);

void main() {
  test('reads the secrets, the address and the client lists', () {
    final settings = AuthSettings.from(
      Environment({
        'SESSION_SECRET': _session,
        'TOKEN_SECRET': _token,
        'PUBLIC_URL': 'https://app.example.com',
        'GOOGLE_CLIENT_IDS': 'one.apps, two.apps ,',
        'APPLE_CLIENT_IDS': '',
      }),
    );
    expect(settings.sessionSecret, _session);
    expect(settings.tokenSecret, _token);
    expect(settings.appUrl, Uri.parse('https://app.example.com'));
    expect(settings.googleClientIds, {'one.apps', 'two.apps'});
    expect(settings.appleClientIds, isEmpty);
  });

  test('refuses a missing or short secret, naming it and not its value', () {
    expect(
      () => AuthSettings.from(Environment({'TOKEN_SECRET': _token})),
      throwsA(_naming('SESSION_SECRET')),
    );
    expect(
      () => AuthSettings.from(
        Environment({'SESSION_SECRET': 'short', 'TOKEN_SECRET': _token}),
      ),
      throwsA(_naming('SESSION_SECRET')),
    );
  });

  test('refuses one secret used for both', () {
    expect(
      () => AuthSettings.from(
        Environment({'SESSION_SECRET': _session, 'TOKEN_SECRET': _session}),
      ),
      throwsA(_naming('TOKEN_SECRET')),
    );
  });

  test(
    'reads the secret a rotation replaces, refusing a short or reused one',
    () {
      const previous = 'the-previous-session-secret-of-32-chars';
      expect(
        AuthSettings.from(
          Environment({
            'SESSION_SECRET': _session,
            'TOKEN_SECRET': _token,
            'SESSION_SECRET_PREVIOUS': previous,
          }),
        ).previousSessionSecret,
        previous,
      );
      for (final reused in ['short', _session, _token]) {
        expect(
          () => AuthSettings.from(
            Environment({
              'SESSION_SECRET': _session,
              'TOKEN_SECRET': _token,
              'SESSION_SECRET_PREVIOUS': reused,
            }),
          ),
          throwsA(isA<ConfigurationError>()),
        );
      }
    },
  );

  test('takes the domain of passkeys from PUBLIC_URL, or its own variables', () {
    final defaults = AuthSettings.from(
      Environment({
        'SESSION_SECRET': _session,
        'TOKEN_SECRET': _token,
        'PUBLIC_URL': 'https://app.example.com/path',
      }),
    );
    expect(defaults.passkeyRpId, 'app.example.com');
    expect(defaults.passkeyOrigins, {'https://app.example.com'});
    final own = AuthSettings.from(
      Environment({
        'SESSION_SECRET': _session,
        'TOKEN_SECRET': _token,
        'PASSKEY_RP_ID': 'example.com',
        'PASSKEY_ORIGINS': 'https://app.example.com,https://example.com,android:apk-key-hash:abc',
      }),
    );
    expect(own.passkeyRpId, 'example.com');
    expect(own.passkeyOrigins, hasLength(3));
    expect(
      AuthSettings.from(
        Environment({'SESSION_SECRET': _session, 'TOKEN_SECRET': _token}),
      ).passkeyRpId,
      isNull,
    );
  });

  test('refuses passkey origins outside their domain, or in clear', () {
    for (final origins in [
      'https://evil.test',
      'http://app.example.com',
      'https://notexample.com',
    ]) {
      expect(
        () => AuthSettings.from(
          Environment({
            'SESSION_SECRET': _session,
            'TOKEN_SECRET': _token,
            'PASSKEY_RP_ID': 'example.com',
            'PASSKEY_ORIGINS': origins,
          }),
        ),
        throwsA(_naming('PASSKEY_ORIGINS')),
        reason: origins,
      );
    }
  });

  test('asks for PUBLIC_URL once the mail is configured, not before', () {
    expect(
      AuthSettings.from(
        Environment({'SESSION_SECRET': _session, 'TOKEN_SECRET': _token}),
      ).appUrl,
      isNull,
    );
    expect(
      () => AuthSettings.from(
        Environment({
          'SESSION_SECRET': _session,
          'TOKEN_SECRET': _token,
          'MAIL_URL': 'smtp://localhost:25',
        }),
      ),
      throwsA(_naming('PUBLIC_URL')),
    );
  });

  test('reads the key of Sign in with Apple with its two identifiers', () {
    final settings = AuthSettings.from(
      Environment({
        'SESSION_SECRET': _session,
        'TOKEN_SECRET': _token,
        'APPLE_TEAM_ID': 'TEAM123456',
        'APPLE_KEY_ID': 'KEY1234567',
        'APPLE_PRIVATE_KEY': testP256Pem,
      }),
    );
    expect(
      (settings.appleSigning?.teamId, settings.appleSigning?.keyId),
      ('TEAM123456', 'KEY1234567'),
    );
    expect(
      AuthSettings.from(
        Environment({'SESSION_SECRET': _session, 'TOKEN_SECRET': _token}),
      ).appleSigning,
      isNull,
    );
  });

  test('refuses a key of Sign in with Apple without all three variables', () {
    expect(
      () => AuthSettings.from(
        Environment({
          'SESSION_SECRET': _session,
          'TOKEN_SECRET': _token,
          'APPLE_TEAM_ID': 'TEAM123456',
          'APPLE_PRIVATE_KEY': testP256Pem,
        }),
      ),
      throwsA(_naming('APPLE_KEY_ID')),
    );
  });

  test('refuses an Apple key that does not read, without quoting it', () {
    expect(
      () => AuthSettings.from(
        Environment({
          'SESSION_SECRET': _session,
          'TOKEN_SECRET': _token,
          'APPLE_TEAM_ID': 'TEAM123456',
          'APPLE_KEY_ID': 'KEY1234567',
          'APPLE_PRIVATE_KEY': 'not-a-key-but-a-secret-value',
        }),
      ),
      throwsA(
        allOf(
          _naming('APPLE_PRIVATE_KEY'),
          isA<ConfigurationError>().having(
            (error) => error.toString(),
            'message',
            isNot(contains('not-a-key-but-a-secret-value')),
          ),
        ),
      ),
    );
  });

  test('reads an OpenID Connect provider by the name a role gives it', () {
    final settings = AuthSettings.from(
      Environment({
        'SESSION_SECRET': _session,
        'TOKEN_SECRET': _token,
        'OPENID_AZURE_AD_ISSUER': 'https://login.microsoftonline.com/tenant-1/v2.0',
        'OPENID_AZURE_AD_CLIENT_IDS': 'back-office, ',
      }),
    );
    final provider = settings.openIdOf('azure-ad');
    expect(provider?.issuer, 'https://login.microsoftonline.com/tenant-1/v2.0');
    expect(provider?.clientIds, {'back-office'});
    expect(settings.openIdOf('keycloak'), isNull);
  });

  test('refuses an OpenID Connect issuer in clear, or without clients', () {
    AuthSettings settings(Map<String, String> provider) => AuthSettings.from(
      Environment({
        'SESSION_SECRET': _session,
        'TOKEN_SECRET': _token,
        ...provider,
      }),
    );
    expect(
      () => settings({
        'OPENID_SSO_ISSUER': 'http://sso.example.com',
        'OPENID_SSO_CLIENT_IDS': 'back-office',
      }).openIdOf('sso'),
      throwsA(_naming('OPENID_SSO_ISSUER')),
    );
    expect(
      () => settings({
        'OPENID_SSO_ISSUER': 'https://sso.example.com?tenant=1',
        'OPENID_SSO_CLIENT_IDS': 'back-office',
      }).openIdOf('sso'),
      throwsA(_naming('OPENID_SSO_ISSUER')),
    );
    expect(
      () => settings({
        'OPENID_SSO_ISSUER': 'https://sso.example.com',
      }).openIdOf('sso'),
      throwsA(_naming('OPENID_SSO_CLIENT_IDS')),
    );
  });
}
