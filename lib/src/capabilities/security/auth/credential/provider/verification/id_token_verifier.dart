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

import 'package:engine/kit.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/identity_provider.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/verification/provider_key_set.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/verified_identity.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/types/values/clock.dart';

/// Checks the identity tokens a provider gives a client, Google, Apple or
/// an OpenID Connect provider, so that the server can open a session for
/// the person they name.
///
/// A token is accepted when one of the provider's current keys signed it
/// with an algorithm the provider allows and the key is made for, its
/// issuer is the provider's, its audience is one of the client identifiers
/// of the project, it was issued for the nonce the client gives, and it
/// has not expired, allowing a minute of difference between the clocks.
/// `none`, the HMAC algorithms and any header that names a critical
/// extension are refused before a key is looked up, and a key is used for
/// its own algorithm only: an RSA key never checks an ES256 signature.
///
/// The nonce binds the token to one sign-in. The server issues it, the
/// client hands the provider either the nonce itself (Google, OpenID
/// Connect) or its SHA-256 in hexadecimal (Apple's sign-in asks for the
/// digest), and sends the nonce itself to the server with the token; the
/// token's `nonce` claim must be one of the two. This class checks the
/// claim only: the flow spends the nonce once the token verifies, so a
/// token and its nonce copied together open nothing. An audience given as
/// a list must hold one of the project's identifiers, and when it holds
/// several, the authorised party (`azp`) must be one of them too, as
/// OpenID Connect requires; a token issued in the future, past the minute
/// of skew, is refused.
///
/// The keys are fetched and kept by a [ProviderKeySet], and the kit of
/// `scribe/core` checks the token (`verifyIdToken`), the same code a
/// TypeScript project runs.
///
/// `AuthRuntime.verifier` builds one per provider the project has client
/// identifiers for, and keeps it with its keys.
///
/// ```dart
/// final verifier = IdTokenVerifier(
///   IdentityProvider.google,
///   audiences: {'1234.apps.googleusercontent.com'},
/// );
/// final identity = await verifier.verify(idToken, nonce: nonce);
/// ```
final class IdTokenVerifier {
  /// A verifier for [provider], accepting tokens meant for [audiences].
  ///
  /// [client] fetches the keys; by default, one that gives up after ten
  /// seconds.
  IdTokenVerifier(this.provider, {required this.audiences, CloudClient? client})
    : _keys = ProviderKeySet(provider, client: client);

  /// The provider whose tokens are checked.
  final IdentityProvider provider;

  /// The client identifiers of the project at the provider.
  final Set<String> audiences;

  /// The difference allowed between the provider's clock and this one.
  static const Duration skew = Duration(minutes: 1);

  /// The keys of [provider], fetched and kept.
  final ProviderKeySet _keys;

  /// The identity [token] proves for the sign-in of [nonce], or null when
  /// it proves nothing.
  ///
  /// It answers null without a fetch when the project has no audience at
  /// the provider, when [nonce] is not 16 to 256 characters, when [token]
  /// is not three base64url parts, or when its header names an algorithm
  /// the provider does not sign with. Throws a [CloudUnavailable] when the
  /// provider's keys cannot be fetched or its discovery document cannot be
  /// used.
  Future<VerifiedIdentity?> verify(
    String token, {
    required String nonce,
  }) async {
    var verdict = _check(token, nonce, _keys.current);
    if (verdict is UnknownIdTokenKey) {
      final keys = await _keys.refresh();
      if (keys == null) return null;
      verdict = _check(token, nonce, keys);
    }
    return switch (verdict) {
      VerifiedIdToken() => VerifiedIdentity(
        provider: provider,
        subject: verdict.subject,
        clientId: verdict.clientId,
        email: verdict.email,
        emailVerified: verdict.emailVerified,
      ),
      _ => null,
    };
  }

  /// Releases the connections of the client.
  void close() => _keys.close();

  /// What [token] proves for the sign-in of [nonce], checked with [keys]
  /// under the issuers, the audiences and the algorithms of [provider].
  IdTokenVerdict _check(String token, String nonce, ProviderKeys? keys) =>
      verifyIdToken(
        token,
        nonce: nonce,
        keys: keys,
        issuers: provider.issuers,
        audiences: audiences,
        algorithms: _keys.algorithms,
        now: Clock.now(),
        skew: skew,
      );
}
