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
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';

/// What a client keeps once a session is open.
@immutable
final class SessionTokens {
  /// Tokens of the session [sessionId] of [accountId].
  const SessionTokens({
    required this.accountId,
    required this.sessionId,
    required this.accessToken,
    required this.accessExpiresAt,
    required this.refreshToken,
    required this.refreshExpiresAt,
    this.deviceToken,
  });

  /// The account the session belongs to.
  final AccountId accountId;

  /// The session, which signing out removes.
  final SessionId sessionId;

  /// The proof sent as `Authorization: Bearer <token>` with each call.
  final String accessToken;

  /// When [accessToken] stops being accepted.
  final DateTime accessExpiresAt;

  /// The secret that trades for new tokens once [accessToken] expires.
  final String refreshToken;

  /// When [refreshToken] stops being accepted, unless used before.
  final DateTime refreshExpiresAt;

  /// The proof that this device is trusted, sent with the next sign-in, or
  /// null when it did not change.
  final String? deviceToken;

  /// These tokens as a response body carries them.
  Map<String, Object?> toJson() => {
    'account_id': accountId,
    'session_id': sessionId,
    'access_token': accessToken,
    'access_expires_at': accessExpiresAt.toIso8601String(),
    'refresh_token': refreshToken,
    'refresh_expires_at': refreshExpiresAt.toIso8601String(),
    if (deviceToken != null) 'device_token': deviceToken,
  };
}
