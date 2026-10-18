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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/apple/apple_signing.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/sealed_box.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The journal of `auth`, which names a revocation Apple did not confirm.
const Logger _log = Logger('auth');

/// What Apple hands back for an authorization code: the person it was
/// issued for and the refresh token that revokes their authorization.
@immutable
final class AppleGrant {
  /// The grant of [refreshToken] for the person [subject].
  const AppleGrant(this.subject, this.refreshToken);

  /// The identifier of the person at Apple, the `sub` of the identity
  /// token that came with the grant.
  final String subject;

  /// The refresh token, which the server keeps sealed to revoke the
  /// authorization when the account is deleted.
  final String refreshToken;
}

/// The calls a server makes to Apple about a person's tokens, trading the
/// authorization code of a sign-in for a refresh token and revoking it, and
/// the seal that keeps that token in the credential of the account.
///
/// The App Store asks an app that signs in with Apple and lets its users
/// delete their account to revoke the person's authorization at Apple on
/// deletion, and Apple only revokes a token it handed the server. The
/// identity token of a sign-in is not one: the server trades the
/// authorization code that comes with it for a refresh token, within the
/// five minutes the code lives, and keeps that.
///
/// Each call carries a client secret signed with the project's key, valid
/// five minutes: Apple accepts six months, but a secret that leaks in a
/// log then opens nothing for long. The refresh token is stored sealed
/// with AES-256-GCM under a key derived from `TOKEN_SECRET`, bound to its
/// account, so that a dump of the base revokes nobody's authorization.
///
/// ```dart
/// final apple = AppleTokens(signing, settings.tokenSecret);
/// final grant = await apple.exchange(code, clientId: 'com.example.app');
/// final sealed = apple.seal(accountId, 'com.example.app', grant!);
/// final revoked = await apple.revokeSealed(accountId, sealed);
/// ```
final class AppleTokens {
  /// The calls signed with [signing], sent under [base], Apple's own by
  /// default, through [client], with tokens sealed under [tokenSecret].
  AppleTokens(
    this.signing,
    String tokenSecret, {
    Uri? base,
    CloudClient? client,
  }) : _box = SealedBox(tokenSecret, 'apple refresh v1'),
       _base = base ?? Uri.https('appleid.apple.com', '/auth/'),
       _client = client ?? CloudClient(timeout: const Duration(seconds: 10));

  /// How long a client secret is valid.
  static const Duration secretLifetime = Duration(minutes: 5);

  /// The key and identifiers that sign the client secrets.
  final AppleSigning signing;

  /// The seal of the refresh tokens.
  final SealedBox _box;

  /// The address under which `token` and `revoke` are served, ending in a
  /// slash.
  final Uri _base;

  /// The client that calls Apple.
  final CloudClient _client;

  /// The grant Apple gives for the authorization [code] it issued to
  /// [clientId], or null when Apple refuses the code: unknown, already
  /// used, older than five minutes, or issued to another client.
  ///
  /// [redirectUri] is the address the sign-in on the web named, which
  /// Apple asks again; an app on a device names none. Throws a
  /// [CloudUnavailable] when Apple does not answer or cannot serve now.
  Future<AppleGrant?> exchange(
    String code, {
    required String clientId,
    String? redirectUri,
  }) async {
    final response = await _post('token', {
      'client_id': clientId,
      'client_secret': clientSecret(clientId),
      'code': code,
      'grant_type': 'authorization_code',
      'redirect_uri': ?redirectUri,
    });
    if (response.status == 400) return null;
    response.ensureSuccess('Apple token');
    if (response.json case {
      'refresh_token': final String refreshToken,
      'id_token': final String idToken,
    }) {
      final subject = _subject(idToken, clientId);
      return subject == null ? null : AppleGrant(subject, refreshToken);
    }
    return null;
  }

  /// Revokes [refreshToken], issued to [clientId], and with it the
  /// person's authorization of the project at Apple, and answers whether
  /// Apple confirmed.
  ///
  /// Apple answers alike for a token it already revoked, so a second call
  /// is harmless. A revocation is never what an account deletion or a
  /// refused sign-in waits on, so a failure throws nothing: it answers
  /// false and writes a warning naming the client and the reason, never
  /// the token, for someone to revoke by hand.
  Future<bool> revoke(String clientId, String refreshToken) async {
    try {
      final response = await _post('revoke', {
        'client_id': clientId,
        'client_secret': clientSecret(clientId),
        'token': refreshToken,
        'token_type_hint': 'refresh_token',
      });
      response.ensureSuccess('Apple revoke');
      return true;
    } on CloudException catch (failure) {
      _log.warning(
        'Apple revocation failed',
        fields: {'client': clientId, 'reason': failure.message},
      );
      return false;
    }
  }

  /// [grant], issued to [clientId], sealed for the credential of
  /// [accountId].
  String seal(AccountId accountId, String clientId, AppleGrant grant) =>
      _box.seal(
        utf8.encode(
          jsonEncode({'client': clientId, 'token': grant.refreshToken}),
        ),
        accountId,
      );

  /// Revokes the refresh token [sealed] holds for [accountId], as [revoke]
  /// does, and answers whether Apple confirmed.
  ///
  /// A [sealed] that does not open for [accountId], altered, of another
  /// account or sealed under another `TOKEN_SECRET`, answers false with a
  /// warning naming the account.
  Future<bool> revokeSealed(AccountId accountId, String sealed) async {
    final opened = _box.open(sealed, accountId);
    final grant = opened == null ? null : jsonDecode(utf8.decode(opened));
    if (grant case {
      'client': final String clientId,
      'token': final String refreshToken,
    }) {
      return revoke(clientId, refreshToken);
    }
    _log.warning(
      'Apple token does not open',
      fields: {'account': accountId},
    );
    return false;
  }

  /// The client secret of [clientId]: a token signed with ES256 by the
  /// project's key, whose subject is [clientId], valid [secretLifetime].
  @visibleForTesting
  String clientSecret(String clientId) {
    final now = Clock.now().millisecondsSinceEpoch ~/ 1000;
    final header = _part({'alg': 'ES256', 'kid': signing.keyId});
    final claims = _part({
      'iss': signing.teamId,
      'iat': now,
      'exp': now + secretLifetime.inSeconds,
      'aud': 'https://appleid.apple.com',
      'sub': clientId,
    });
    final signature = signing.key.sign(utf8.encode('$header.$claims'));
    return '$header.$claims.${encodeBase64Url(signature)}';
  }

  /// Releases the connections of the client.
  void close() => _client.close();

  /// Posts [fields] as a form to the endpoint [name].
  Future<CloudResponse> _post(String name, Map<String, String> fields) =>
      _client.send(
        'POST',
        _base.resolve(name),
        headers: const {'content-type': 'application/x-www-form-urlencoded'},
        body: utf8.encode(Uri(queryParameters: fields).query),
      );

  /// The `sub` of the identity token [idToken] Apple returned with a
  /// grant, or null when the token was not issued to [clientId].
  ///
  /// Its signature is not checked: the token arrives straight from Apple
  /// over TLS, in the answer to a call the server made, which is how
  /// OpenID Connect allows a token endpoint's answer to be trusted.
  static String? _subject(String idToken, String clientId) {
    final parts = idToken.split('.');
    if (parts.length != 3) return null;
    try {
      final claims = jsonDecode(utf8.decode(decodeBase64Url(parts[1])));
      if (claims case {
        'sub': final String subject,
        'aud': final aud,
      } when aud == clientId || (aud is List && aud.contains(clientId))) {
        return subject;
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  /// [json] encoded as one part of a JSON Web Token.
  static String _part(Map<String, Object?> json) =>
      encodeBase64Url(utf8.encode(jsonEncode(json)));
}
