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

import 'package:scribe/src/capabilities/security/auth/credential/provider/identity_provider.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/verification/provider_key_set.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/verified_identity.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/digests.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/http/auth/same_secret.dart';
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
/// The keys are fetched and kept by a [ProviderKeySet].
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
    final parts = token.split('.');
    if (parts.length != 3 || audiences.isEmpty) return null;
    if (nonce.length < 16 || nonce.length > 256) return null;
    final Object? header;
    final Object? claims;
    final List<int> signature;
    try {
      header = jsonDecode(utf8.decode(decodeBase64Url(parts[0])));
      claims = jsonDecode(utf8.decode(decodeBase64Url(parts[1])));
      signature = decodeBase64Url(parts[2]);
    } on FormatException {
      return null;
    }
    if (header
        case {
          'alg': final String algorithm,
          'kid': final String keyId,
        }
        when !header.containsKey('crit') &&
            _keys.algorithms.contains(algorithm)) {
      final key = await _keys.key(keyId);
      if (key == null ||
          key.algorithm != algorithm ||
          !_keys.algorithms.contains(algorithm) ||
          !key.verifies(utf8.encode('${parts[0]}.${parts[1]}'), signature)) {
        return null;
      }
      return _identity(claims, nonce);
    }
    return null;
  }

  /// Releases the connections of the client.
  void close() => _keys.close();

  /// The identity [claims] name, or null when their issuer, audience,
  /// nonce, issue time or expiry refuses them.
  VerifiedIdentity? _identity(Object? claims, String nonce) {
    if (claims case {
      'iss': final String issuer,
      'aud': final Object audience,
      'sub': final String subject,
      'exp': final int expiry,
      'nonce': final String claimed,
    }) {
      final now = Clock.now();
      final expiresAt = _instant(expiry);
      final issuedAt = claims['iat'];
      final clientId = _clientOf(audience, claims['azp']);
      if (!provider.issuers.contains(issuer) ||
          subject.isEmpty ||
          subject.length > 255 ||
          clientId == null ||
          !(sameSecret(claimed, nonce) ||
              sameSecret(claimed, sha256Hex(nonce))) ||
          !now.subtract(skew).isBefore(expiresAt) ||
          (issuedAt is int && _instant(issuedAt).isAfter(now.add(skew)))) {
        return null;
      }
      final email = claims['email'];
      return VerifiedIdentity(
        provider: provider,
        subject: subject,
        clientId: clientId,
        email: email is String ? email : null,
        emailVerified: switch (claims['email_verified']) {
          true || 'true' => true,
          _ => false,
        },
      );
    }
    return null;
  }

  /// The client of the project a token whose `aud` is [audience] and
  /// `azp` is [party] was issued for, or null when it is none of
  /// [audiences]: a single audience of the project, or a list that holds
  /// one, with an authorised party of the project when the list holds
  /// several.
  String? _clientOf(Object audience, Object? party) => switch (audience) {
    final String single when audiences.contains(single) => single,
    [final String single] when audiences.contains(single) => single,
    final List<Object?> several
        when several.any(audiences.contains) &&
            party is String &&
            audiences.contains(party) =>
      party,
    _ => null,
  };

  /// The instant [seconds] after the epoch, in UTC.
  static DateTime _instant(int seconds) =>
      DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
}
