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

/// The keys of the sessions, derived from `SESSION_SECRET` and, while a new
/// secret replaces it, from `SESSION_SECRET_PREVIOUS`.
///
/// Changing the session secret would otherwise sign every person out at
/// once. With two secrets, access tokens are signed with the current one
/// and accepted under both, each named in its header by a key identifier
/// (`kid`), so a secret is replaced in two deployments without a sign-out:
/// the first sets the new secret and moves the old one to
/// `SESSION_SECRET_PREVIOUS`, and the second, a quarter of an hour later
/// when no token of the old key is still alive, removes it. The kit of
/// `scribe/core` derives the keys and signs, so a TypeScript instance of
/// the same project checks the same tokens.
///
/// The refresh secrets are derived with the current secret only. A refresh
/// retried in the seconds after the switch therefore gets a secret the
/// server never stored, and its session ends; the window is fifteen
/// seconds, once per rotation, which is cheaper than keeping two chains.
///
/// ```dart
/// final keys = SessionKeys(settings.sessionSecret, previous: settings.previousSessionSecret);
/// final token = accessToken.sign(keys.signing);
/// AccessToken.verify(token, keys);
/// ```
@immutable
final class SessionKeys {
  /// The keys of [current], and of [previous] while it rotates out.
  SessionKeys(String current, {String? previous})
    : _tokens = AccessTokenKeys(current, previous: previous),
      refresh = deriveKey(current, 'refresh-token v1') {
    signing = SigningKey._(_tokens);
  }

  /// The keys of the access tokens in the kit: the current one signs, both
  /// check.
  final AccessTokenKeys _tokens;

  /// The key that signs new access tokens, the current secret's.
  late final SigningKey signing;

  /// The key of the chain of refresh secrets, from the current secret.
  final List<int> refresh;

  /// The claims of [token] when one of the keys signed it and it has not
  /// expired at [now]; null otherwise.
  AccessTokenClaims? verify(String token, DateTime now) =>
      _tokens.verify(token, now: now);
}

/// The key that signs access tokens, which [SessionKeys.signing] gives.
///
/// It is a distinct type so that a token is signed only through
/// [SessionKeys]: its keys never leave the kit.
@immutable
final class SigningKey {
  /// The signing key of [_tokens].
  const SigningKey._(this._tokens);

  /// The keys of the access tokens in the kit.
  final AccessTokenKeys _tokens;

  /// The token of [claims], signed with the current secret.
  String sign(AccessTokenClaims claims) => _tokens.sign(claims);
}
