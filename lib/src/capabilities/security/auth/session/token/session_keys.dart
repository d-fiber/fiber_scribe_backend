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

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/digests.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';

/// The keys of the sessions, derived from `SESSION_SECRET` and, while a new
/// secret replaces it, from `SESSION_SECRET_PREVIOUS`.
///
/// Changing the session secret used to sign every person out at once. With
/// two secrets, access tokens are signed with the current one and accepted
/// under both, each named in its header by a key identifier (`kid`), so a
/// secret is replaced in two deployments without a sign-out: the first
/// sets the new secret and moves the old one to `SESSION_SECRET_PREVIOUS`,
/// and the second, a quarter of an hour later when no token of the old key
/// is still alive, removes it.
///
/// The refresh secrets are derived with the current secret only. A refresh
/// retried in the seconds after the switch therefore gets a secret the
/// server never stored, and its session ends; the window is fifteen
/// seconds, once per rotation, which is cheaper than keeping two chains.
///
/// ```dart
/// final keys = SessionKeys(settings.sessionSecret, previous: settings.previousSessionSecret);
/// final token = accessToken.sign(keys.signing);
/// keys.signer(header); // the key that signed a token of that header
/// ```
@immutable
final class SessionKeys {
  /// The keys of [current], with those of [previous] still accepted.
  SessionKeys(String current, {String? previous})
    : signing = SigningKey._(deriveKey(current, 'access-token v1')),
      refresh = deriveKey(current, 'refresh-token v1'),
      _previous = previous == null
          ? null
          : SigningKey._(deriveKey(previous, 'access-token v1'));

  /// The key that signs every new access token.
  final SigningKey signing;

  /// The key of the chain of refresh secrets.
  final List<int> refresh;

  /// The key of the previous secret, which checks the access tokens it
  /// signed until they expire, or null.
  final SigningKey? _previous;

  /// The key whose header is [header], the first part of a token as it was
  /// written, or null when no key of this server wrote it.
  SigningKey? signer(String header) {
    if (header == signing.header) return signing;
    final previous = _previous;
    return previous != null && header == previous.header ? previous : null;
  }
}

/// A key that signs access tokens with HMAC-SHA256, and the header that
/// names it.
@immutable
final class SigningKey {
  /// The key made of the derived bytes it is given, named by the start of
  /// its own HMAC of `kid`.
  SigningKey._(this._bytes)
    : header = encodeBase64Url(
        utf8.encode(
          jsonEncode({
            'alg': 'HS256',
            'typ': 'JWT',
            'kid': Hmac(
              sha256,
              _bytes,
            ).convert(utf8.encode('kid')).toString().substring(0, 16),
          }),
        ),
      );

  /// The bytes of the key, derived from a session secret.
  final List<int> _bytes;

  /// The first part of every token this key signs, in base64url: the
  /// algorithm, the type and the key identifier, which says nothing of
  /// the key itself.
  final String header;

  /// The HMAC-SHA256 of [input] with this key, in base64url.
  String sign(String input) =>
      encodeBase64Url(Hmac(sha256, _bytes).convert(utf8.encode(input)).bytes);
}
