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
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/security/auth/session/token/session_keys.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The short-lived proof a client sends with each call: a JSON Web Token
/// signed with HMAC-SHA256.
///
/// It names the account, its role and its session, and is checked without
/// reaching the database. Its header names the key that signed it, and
/// only the exact headers of the keys of this server are read: a token
/// announcing another algorithm, `none` included, or another key, is
/// refused before its signature is looked at. The kit of `scribe/core`
/// writes and checks it, the same code for every instance of the fleet.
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
  String sign(SigningKey key) => key.sign(
    AccessTokenClaims(
      subject: accountId,
      role: role,
      session: sessionId,
      expiresAt: expiresAt,
    ),
  );

  /// The token [text] holds, when one of [keys] signed it and it has not
  /// expired; null otherwise, whatever the reason.
  ///
  /// The reason is not given: a caller with a bad token learns nothing it
  /// could use to make a better one.
  static AccessToken? verify(String text, SessionKeys keys) {
    final claims = keys.verify(text, Clock.now());
    if (claims == null) return null;
    return AccessToken(
      accountId: AccountId(claims.subject),
      role: claims.role,
      sessionId: SessionId(claims.session),
      expiresAt: claims.expiresAt,
    );
  }
}
