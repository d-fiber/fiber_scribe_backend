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
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:scribe/src/capabilities/security/auth/session/token/session_keys.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/http/auth/same_secret.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The short-lived proof a client sends with each call: a JSON Web Token
/// signed with HMAC-SHA256.
///
/// It names the account, its role and its session, and is checked without
/// reaching the database. Its header names the key that signed it, and
/// only the exact headers of the keys of this server are read: a token
/// announcing another algorithm, `none` included, or another key, is
/// refused before its signature is looked at.
///
/// ```dart
/// final text = token.sign(keys.signing);
/// AccessToken.verify(text, keys)?.accountId; // token.accountId
/// ```
@immutable
final class AccessToken {
  /// A token for [accountId] of [role], through [sessionId], valid until
  /// [expiresAt].
  const AccessToken({
    required this.accountId,
    required this.role,
    required this.sessionId,
    required this.expiresAt,
  });

  /// The account the token speaks for.
  final AccountId accountId;

  /// The role of that account when the token was issued.
  final String role;

  /// The session the token belongs to, which a revocation removes.
  final SessionId sessionId;

  /// When the token stops being accepted, to the second.
  final DateTime expiresAt;

  /// This token, signed with [key].
  String sign(SigningKey key) {
    final payload = encodeBase64Url(
      utf8.encode(
        jsonEncode({
          'sub': accountId,
          'role': role,
          'sid': sessionId,
          'exp': expiresAt.millisecondsSinceEpoch ~/ 1000,
        }),
      ),
    );
    final signed = '${key.header}.$payload';
    return '$signed.${key.sign(signed)}';
  }

  /// The token [text] holds, when one of [keys] signed it and it has not
  /// expired; null otherwise, whatever the reason.
  ///
  /// The reason is not given: a caller with a bad token learns nothing it
  /// could use to make a better one.
  static AccessToken? verify(String text, SessionKeys keys) {
    final parts = text.split('.');
    if (parts.length != 3) return null;
    final key = keys.signer(parts[0]);
    if (key == null) return null;
    final expected = key.sign('${parts[0]}.${parts[1]}');
    if (!sameSecret(expected, parts[2])) return null;
    try {
      final claims = jsonDecode(utf8.decode(decodeBase64Url(parts[1])));
      if (claims case {
        'sub': final String accountId,
        'role': final String role,
        'sid': final String sessionId,
        'exp': final int expiry,
      }) {
        final expiresAt = DateTime.fromMillisecondsSinceEpoch(
          expiry * 1000,
          isUtc: true,
        );
        if (!Clock.now().isBefore(expiresAt)) return null;
        return AccessToken(
          accountId: AccountId(accountId),
          role: role,
          sessionId: SessionId(sessionId),
          expiresAt: expiresAt,
        );
      }
      return null;
    } on FormatException {
      return null;
    }
  }
}
