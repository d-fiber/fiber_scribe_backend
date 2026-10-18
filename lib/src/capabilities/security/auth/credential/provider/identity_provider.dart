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
import 'package:scribe/src/capabilities/security/auth/auth_settings.dart';

/// A provider whose identity tokens can open a session: Google, Apple, or
/// an OpenID Connect provider a role names, such as Microsoft, Keycloak,
/// Auth0 or Okta.
///
/// It says who signs the tokens and how: the issuers a token may name,
/// where the keys are published, the algorithms the keys sign with, and
/// the client identifiers of the project a token must be issued to. The
/// three cases differ in where those come from: Google and Apple are fixed
/// here and read their clients in [AuthSettings], an OpenID Connect
/// provider is built from the issuer and the clients the environment
/// gives, and finds its keys through the discovery document of the issuer.
/// A sign-in that treats one of them apart, Apple and its authorization
/// code, matches on [AppleProvider], which the compiler keeps exhaustive.
///
/// ```dart
/// final keycloak = IdentityProvider.openId(
///   'keycloak',
///   'https://sso.example.com/realms/staff',
///   clientIds: {'scribe-app'},
/// );
/// keycloak.name; // openid:keycloak
/// ```
@immutable
sealed class IdentityProvider {
  /// The provider [name], trusting tokens of [issuers] signed with one of
  /// [algorithms] by the keys at [keys], or by the keys its discovery
  /// document names when [keys] is null.
  const IdentityProvider._(
    this.name, {
    required this.issuers,
    required this.algorithms,
    this.keys,
  });

  /// The OpenID Connect provider the role names [openIdName], whose tokens
  /// name [issuer], exactly as the environment writes it, and are issued
  /// to one of [clientIds].
  factory IdentityProvider.openId(
    String openIdName,
    String issuer, {
    Set<String> clientIds,
  }) = OpenIdProvider;

  /// Google, whose keys are published at `www.googleapis.com`.
  static final IdentityProvider google = GoogleProvider();

  /// Apple, whose keys are published at `appleid.apple.com`.
  static final IdentityProvider apple = AppleProvider();

  /// What starts the stored name of an OpenID Connect provider, so that
  /// none can take the name of Google, Apple or a password.
  static const String openIdPrefix = 'openid:';

  /// The name stored with the credential and given as the method of the
  /// account events: `google`, `apple`, or `openid:` then the name the
  /// role gave, such as `openid:keycloak`.
  final String name;

  /// Where the provider publishes the keys that sign its tokens, or null
  /// when its discovery document names it.
  final Uri? keys;

  /// The issuers a token of this provider names.
  final Set<String> issuers;

  /// The algorithms of the signatures this provider's tokens may carry.
  final Set<String> algorithms;

  /// The discovery document that names the keys and the algorithms, or
  /// null for a provider whose keys are fixed.
  Uri? get discovery => null;

  /// The client identifiers of the project at this provider, read in
  /// [settings] or given with the provider; empty turns it off.
  Set<String> clientIdsIn(AuthSettings settings);

  /// This provider with its keys fetched from [keys] instead, which tests
  /// point at a local key set.
  @internal
  IdentityProvider withKeys(Uri keys);
}

/// Google: its keys at `www.googleapis.com`, RS256, and the clients of
/// `GOOGLE_CLIENT_IDS`.
final class GoogleProvider extends IdentityProvider {
  /// Google, its keys read at [keys] when given.
  GoogleProvider({Uri? keys})
    : super._(
        'google',
        keys: keys ?? Uri.https('www.googleapis.com', '/oauth2/v3/certs'),
        issuers: const {'accounts.google.com', 'https://accounts.google.com'},
        algorithms: const {'RS256'},
      );

  @override
  Set<String> clientIdsIn(AuthSettings settings) => settings.googleClientIds;

  @override
  GoogleProvider withKeys(Uri keys) => GoogleProvider(keys: keys);
}

/// Apple: its keys at `appleid.apple.com`, RS256, and the clients of
/// `APPLE_CLIENT_IDS`.
///
/// A sign-in with Apple also trades the authorization code of the sign-in
/// for a refresh token once the project set a key of Sign in with Apple,
/// so that a deleted account is revoked at Apple.
final class AppleProvider extends IdentityProvider {
  /// Apple, its keys read at [keys] when given.
  AppleProvider({Uri? keys})
    : super._(
        'apple',
        keys: keys ?? Uri.https('appleid.apple.com', '/auth/keys'),
        issuers: const {'https://appleid.apple.com'},
        algorithms: const {'RS256'},
      );

  @override
  Set<String> clientIdsIn(AuthSettings settings) => settings.appleClientIds;

  @override
  AppleProvider withKeys(Uri keys) => AppleProvider(keys: keys);
}

/// An OpenID Connect provider a role names, whose keys and algorithms its
/// discovery document announces.
///
/// Its keys sign with RS256 or ES256, those of them the document
/// announces; `none` and the HMAC algorithms are never accepted, since a
/// key the provider publishes is public, and an HMAC made with it proves
/// nothing.
final class OpenIdProvider extends IdentityProvider {
  /// The provider the role names [openIdName], whose tokens name [issuer]
  /// and are issued to one of [clientIds], its keys read at [keys] when
  /// given rather than from its discovery document.
  OpenIdProvider(
    String openIdName,
    this.issuer, {
    this.clientIds = const {},
    Uri? keys,
  }) : super._(
         '${IdentityProvider.openIdPrefix}$openIdName',
         keys: keys,
         issuers: {issuer},
         algorithms: const {'RS256', 'ES256'},
       );

  /// The issuer of the tokens, exactly as the environment writes it.
  final String issuer;

  /// The client identifiers of the project at this provider.
  final Set<String> clientIds;

  @override
  Uri get discovery {
    final base = issuer.endsWith('/')
        ? issuer.substring(0, issuer.length - 1)
        : issuer;
    return Uri.parse('$base/.well-known/openid-configuration');
  }

  @override
  Set<String> clientIdsIn(AuthSettings settings) => clientIds;

  @override
  OpenIdProvider withKeys(Uri keys) => OpenIdProvider(
    name.substring(IdentityProvider.openIdPrefix.length),
    issuer,
    clientIds: clientIds,
    keys: keys,
  );
}
