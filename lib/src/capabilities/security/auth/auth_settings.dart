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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/webauthn/passkey_domain.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/apple/apple_signing.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/open_id_settings.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The secrets, client identifiers and application address `auth` reads
/// from the environment.
///
/// The generated server reads them with [AuthSettings.from] once the
/// project declares a role; a test builds them with their values.
///
/// | Variable | Required | Holds |
/// | --- | --- | --- |
/// | `SESSION_SECRET` | yes | the key of the access tokens and refresh secrets, 32 characters at least |
/// | `SESSION_SECRET_PREVIOUS` | no | the secret `SESSION_SECRET` replaces, whose access tokens are still accepted |
/// | `TOKEN_SECRET` | yes | the key of the one-time tokens, 32 characters at least, not `SESSION_SECRET` |
/// | `PUBLIC_URL` | with `MAIL_URL` | the application the links of the emails open |
/// | `GOOGLE_CLIENT_IDS` | no | the client identifiers at Google, separated by commas |
/// | `APPLE_CLIENT_IDS` | no | the client identifiers at Apple, separated by commas |
/// | `APPLE_TEAM_ID` | with the two below | the identifier of the developer team at Apple |
/// | `APPLE_KEY_ID` | with the two others | the identifier of the Sign in with Apple key |
/// | `APPLE_PRIVATE_KEY` | with the two above | the PEM of that key, its `.p8` file |
/// | `PASSKEY_RP_ID` | no | the domain passkeys are made for, the host of `PUBLIC_URL` by default |
/// | `PASSKEY_ORIGINS` | no | the origins that use passkeys, separated by commas, the origin of `PUBLIC_URL` by default |
/// | `OPENID_<NAME>_ISSUER` | for each OpenID Connect provider a role names | the issuer of the provider, exactly as its tokens write it |
/// | `OPENID_<NAME>_CLIENT_IDS` | with the issuer | the client identifiers at that provider, separated by commas |
///
/// `<NAME>` is the name a role gives the provider with
/// `AuthClientBuilder.openId`, in upper case with underscores for dashes:
/// `..openId('azure-ad')` reads `OPENID_AZURE_AD_ISSUER`. The two are read
/// when `AuthCapability.open` meets a role that names the provider, since
/// only the roles know which providers exist.
///
/// ```dart
/// final settings = AuthSettings.from(Environment.current);
/// ```
@immutable
final class AuthSettings {
  /// Settings made of their values, for tests.
  const AuthSettings({
    required this.sessionSecret,
    required this.tokenSecret,
    this.previousSessionSecret,
    this.appUrl,
    this.googleClientIds = const {},
    this.appleClientIds = const {},
    this.appleSigning,
    this.passkeyRpId,
    this.passkeyOrigins = const {},
    this.openIdProviders = const {},
  }) : _environment = null;

  /// The settings [AuthSettings.from] reads, with the environment kept
  /// for the OpenID Connect providers the roles name.
  const AuthSettings._read(
    this._environment, {
    required this.sessionSecret,
    required this.tokenSecret,
    required this.previousSessionSecret,
    required this.appUrl,
    required this.googleClientIds,
    required this.appleClientIds,
    required this.appleSigning,
    required this.passkeyRpId,
    required this.passkeyOrigins,
  }) : openIdProviders = const {};

  /// The settings in [environment].
  ///
  /// `SESSION_SECRET` and `TOKEN_SECRET` are required, of 32 characters at
  /// least, and different. `SESSION_SECRET_PREVIOUS`, while a secret is
  /// being replaced, has 32 characters at least and differs from both. `PUBLIC_URL` is required when `MAIL_URL` is set,
  /// since a reset link or a proof of email opens a page of the
  /// application. `GOOGLE_CLIENT_IDS` and `APPLE_CLIENT_IDS` are lists
  /// separated by commas, empty to turn the provider off. `APPLE_TEAM_ID`,
  /// `APPLE_KEY_ID` and `APPLE_PRIVATE_KEY` come together or not at all,
  /// and the key must read as a key on P-256. Throws a
  /// [ConfigurationError] that never quotes a value.
  factory AuthSettings.from(Environment environment) {
    final session = _secret(environment, 'SESSION_SECRET');
    final token = _secret(environment, 'TOKEN_SECRET');
    if (session == token) {
      throw ConfigurationError.invalid(
        'TOKEN_SECRET',
        'a secret other than SESSION_SECRET',
      );
    }
    final previous = environment.get<String?>('SESSION_SECRET_PREVIOUS') == null
        ? null
        : _secret(environment, 'SESSION_SECRET_PREVIOUS');
    if (previous == session || previous == token) {
      throw ConfigurationError.invalid(
        'SESSION_SECRET_PREVIOUS',
        'the secret SESSION_SECRET replaces, other than both current secrets',
      );
    }
    final mails = environment.get<String?>('MAIL_URL') != null;
    final appUrl = mails
        ? environment.get<Uri>('PUBLIC_URL')
        : environment.get<Uri?>('PUBLIC_URL');
    final (rpId, origins) = passkeyDomainOf(environment, appUrl);
    return AuthSettings._read(
      environment,
      sessionSecret: session,
      tokenSecret: token,
      previousSessionSecret: previous,
      appUrl: appUrl,
      googleClientIds: environment
          .get<List<String>>('GOOGLE_CLIENT_IDS', fallback: const [])
          .toSet(),
      appleClientIds: environment
          .get<List<String>>('APPLE_CLIENT_IDS', fallback: const [])
          .toSet(),
      appleSigning: AppleSigning.fromEnvironment(environment),
      passkeyRpId: rpId,
      passkeyOrigins: origins,
    );
  }

  /// The key that signs access tokens and derives refresh tokens.
  final String sessionSecret;

  /// The session secret [sessionSecret] replaces, whose access tokens are
  /// still accepted until they expire, or null outside a rotation.
  final String? previousSessionSecret;

  /// The key under which one-time tokens are stored.
  final String tokenSecret;

  /// The address of the application whose pages spend the links of the
  /// emails, or null, in which case no link is sent.
  final Uri? appUrl;

  /// The client identifiers of the project at Google.
  final Set<String> googleClientIds;

  /// The client identifiers of the project at Apple.
  final Set<String> appleClientIds;

  /// The key the project signs its calls to Apple with, or null, in which
  /// case a sign-in with Apple asks no authorization code and an account
  /// deleted is not revoked at Apple.
  final AppleSigning? appleSigning;

  /// The domain passkeys are made for, such as `example.com`, or null when
  /// the project serves none.
  final String? passkeyRpId;

  /// The origins whose pages and apps use the passkeys, such as
  /// `https://example.com` or `android:apk-key-hash:...`.
  final Set<String> passkeyOrigins;

  /// The OpenID Connect providers given with their values, by the name a
  /// role gives them, for tests; [AuthSettings.from] reads them from the
  /// environment instead.
  final Map<String, OpenIdSettings> openIdProviders;

  /// The environment [AuthSettings.from] read, where [openIdOf] finds the
  /// providers the roles name, or null for settings made of their values.
  final Environment? _environment;

  /// The settings of the OpenID Connect provider a role names [name], or
  /// null when neither [openIdProviders] nor the environment gives its
  /// issuer.
  ///
  /// The issuer is `OPENID_<NAME>_ISSUER`, an https address, or http on
  /// this machine, and the client identifiers `OPENID_<NAME>_CLIENT_IDS`,
  /// at least one. Throws a [ConfigurationError] that never quotes a value
  /// when the issuer is not such an address, or when it comes without
  /// client identifiers.
  ///
  /// ```dart
  /// settings.openIdOf('azure-ad'); // reads OPENID_AZURE_AD_ISSUER
  /// ```
  OpenIdSettings? openIdOf(String name) {
    final given = openIdProviders[name];
    final environment = _environment;
    if (given != null || environment == null) return given;
    return OpenIdSettings.fromEnvironment(environment, name);
  }

  /// The secret [name] of [environment].
  ///
  /// Throws a [ConfigurationError] naming it when it is missing or shorter
  /// than 32 characters.
  static String _secret(Environment environment, String name) {
    final value = environment.get<String>(name);
    if (value.length < 32) {
      throw ConfigurationError.invalid(
        name,
        'a secret of 32 characters at least',
      );
    }
    return value;
  }
}
