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

import 'dart:math';

import 'package:scribe/src/capabilities/security/auth/crypto/digests.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/types/values/clock.dart';

/// Codes and links spent once: a sign-in code, a password reset, an email
/// proof, the code of a sign-up.
///
/// Only the HMAC of the secret, keyed with the token secret of the server,
/// is written: a copy of the table gives no usable token. A new token of a
/// role, a purpose and an address removes the ones it replaces, so only the
/// last code or link sent works, and an email read late cannot be used
/// after a newer one. Each token remembers the address it was sent to,
/// which its flow compares with the account's before it acts.
///
/// Each guess takes one attempt on the row itself before its secret is
/// compared, and the fifth wrong one removes the token: a six-digit code is
/// compared at most [maxAttempts] times, even against guesses sent all at
/// once, whether or not Valkey answers; a ticket, whose secret cannot be
/// guessed, counts its misses after the comparison ([checkTicket]).
/// Spending removes the row, in one statement that only one caller can
/// win, so a token presented twice finds nothing the second time.
///
/// ```dart
/// final tokens = OneTimeTokens(settings.tokenSecret);
/// final link = await tokens.link(accountId, 'user', TokenPurpose.passwordReset, 'ada@example.com');
/// await tokens.spendLink(link, TokenPurpose.passwordReset); // the token
/// await tokens.spendLink(link, TokenPurpose.passwordReset); // null
/// ```
final class OneTimeTokens {
  /// Tokens keyed with the token secret of the server.
  OneTimeTokens(this._secret);

  /// How many wrong secrets a token takes before it is removed.
  static const int maxAttempts = 5;

  /// The source of the codes and secrets, drawn from the system.
  static final Random _random = Random.secure();

  /// The token secret of the server, the key of the HMAC.
  final String _secret;

  /// The challenge that names a new code of six digits for [purpose] in
  /// [role], sent to [target] for the device [deviceKey], and the code
  /// itself.
  ///
  /// [accountId] is the account the code opens, null for a sign-up whose
  /// account does not exist yet, which keeps what it will be made of in
  /// [payload]. The codes of that role, purpose and address sent before
  /// stop working.
  Future<(PendingTokenId, String)> code({
    required String role,
    required TokenPurpose purpose,
    required String target,
    required String deviceKey,
    AccountId? accountId,
    String? payload,
  }) async {
    final challenge = PendingTokenId(_randomText(16));
    final code = _random.nextInt(1000000).toString().padLeft(6, '0');
    await _replace(
      PendingTokenDraft(
        id: challenge,
        accountId: accountId,
        role: role,
        purpose: purpose,
        secretHash: hmacHex(_secret, code),
        target: target,
        deviceKey: deviceKey,
        payload: payload,
        expiresAt: Clock.now().add(purpose.lifetime),
      ),
    );
    return (challenge, code);
  }

  /// A challenge shaped like the ones [code] answers, which names no code.
  ///
  /// A flow that must not say whether an address is in use answers it
  /// where it sends no code, so the two answers cannot be told apart, and
  /// confirming it fails as a wrong code does.
  PendingTokenId decoy() => PendingTokenId(_randomText(16));

  /// A link token for [accountId] of [role] and [purpose], sent to
  /// [target], `<id>.<secret>`.
  ///
  /// The links of that role, purpose and address sent before stop working.
  Future<String> link(
    AccountId accountId,
    String role,
    TokenPurpose purpose,
    String target,
  ) async {
    final id = PendingTokenId(_randomText(16));
    final secret = _randomText(32);
    await _replace(
      PendingTokenDraft(
        id: id,
        accountId: accountId,
        role: role,
        purpose: purpose,
        secretHash: hmacHex(_secret, secret),
        target: target,
        expiresAt: Clock.now().add(purpose.lifetime),
      ),
    );
    return '$id.$secret';
  }

  /// A ticket of [purpose] for [accountId] of [role], held by the device
  /// [deviceKey], `<id>.<secret>`, with [payload] kept until it is spent.
  ///
  /// A ticket is what a client holds between two steps of a sign-in, the
  /// password then the second factor: it proves the first step without
  /// opening a session. The tickets of that role, purpose and account
  /// issued before stop working.
  Future<String> ticket({
    required String role,
    required TokenPurpose purpose,
    required AccountId accountId,
    required String deviceKey,
    String? payload,
  }) async {
    final id = PendingTokenId(_randomText(16));
    final secret = _randomText(32);
    await _replace(
      PendingTokenDraft(
        id: id,
        accountId: accountId,
        role: role,
        purpose: purpose,
        secretHash: hmacHex(_secret, secret),
        target: accountId,
        deviceKey: deviceKey,
        payload: payload,
        expiresAt: Clock.now().add(purpose.lifetime),
      ),
    );
    return '$id.$secret';
  }

  /// The token of the ticket [ticket], of one of [purposes] in [role], held
  /// by the device [deviceKey], when it is good; it stays in place.
  ///
  /// The step after a ticket may fail, a wrong code of the authenticator
  /// app, and the person tries again with the same ticket: [remove] spends
  /// it once that step succeeded. A wrong secret counts one attempt, and the
  /// one that reaches [maxAttempts] removes the ticket.
  ///
  /// Unlike [spend], the secret is compared before the attempt is counted:
  /// a ticket carries 32 random bytes, which no number of guesses sent at
  /// once can find, while reserving an attempt for each check would refuse
  /// a right ticket presented [maxAttempts] times at once.
  Future<PendingToken?> checkTicket(
    String ticket, {
    required String role,
    required Set<TokenPurpose> purposes,
    required String deviceKey,
  }) async {
    final dot = ticket.indexOf('.');
    if (dot < 1) return null;
    final id = PendingTokenId(ticket.substring(0, dot));
    final token = await pendingTokenTable.find(id);
    if (token == null ||
        !purposes.contains(token.purpose) ||
        token.role != role ||
        token.deviceKey != deviceKey ||
        token.attempts >= maxAttempts ||
        !Clock.now().isBefore(token.expiresAt)) {
      return null;
    }
    final secret = hmacHex(_secret, ticket.substring(dot + 1));
    if (sameDigest(token.secretHash, secret)) return token;
    await _miss(id);
    return null;
  }

  /// A new challenge of [purpose] in [role], for [accountId] when it is
  /// known, held by [deviceKey], as the base64url of 32 random bytes that a
  /// passkey signs or an identity token carries as its nonce.
  ///
  /// The challenge comes back alone, inside the client data the passkey
  /// signed or beside the identity token, so the token is found by a
  /// digest of the challenge itself, and only the HMAC of the challenge is
  /// stored. The challenges of that role, purpose and holder issued before
  /// stop working.
  Future<String> challenge({
    required String role,
    required TokenPurpose purpose,
    required String deviceKey,
    AccountId? accountId,
  }) async {
    final challenge = _randomText(32);
    await _replace(
      PendingTokenDraft(
        id: _challengeId(challenge),
        accountId: accountId,
        role: role,
        purpose: purpose,
        secretHash: hmacHex(_secret, challenge),
        target: deviceKey,
        deviceKey: deviceKey,
        expiresAt: Clock.now().add(purpose.lifetime),
      ),
    );
    return challenge;
  }

  /// Spends the [challenge] a passkey signed or an identity token carried,
  /// of [purpose] in [role], held by [deviceKey], and answers its token, or
  /// null when it is unknown, spent, expired, or held by another device.
  ///
  /// The removal is one statement that only one caller can win, so two
  /// requests that present the same challenge at once spend it once.
  Future<PendingToken?> spendChallenge(
    String challenge, {
    required String role,
    required TokenPurpose purpose,
    required String deviceKey,
  }) {
    if (challenge.isEmpty || challenge.length > 128) return Future.value();
    return spend(
      _challengeId(challenge),
      {purpose},
      challenge,
      role: role,
      deviceKey: deviceKey,
    );
  }

  /// The identifier of the token of [challenge]: the start of its SHA-256,
  /// which says nothing of the challenge.
  static PendingTokenId _challengeId(String challenge) =>
      PendingTokenId('pk${sha256Hex(challenge).substring(0, 30)}');

  /// Spends the token [id] a check let through, and answers whether this
  /// call is the one that spent it.
  Future<bool> remove(PendingTokenId id) async =>
      switch (await pendingTokenTable.where((o) => o.id.eq(id)).delete()) {
        Written(value: 1) => true,
        _ => false,
      };

  /// Spends the code [code] of the challenge [id], sent in [role] for one
  /// of [purposes] to the device [deviceKey], and answers its token, or
  /// null, as [spend] does.
  Future<PendingToken?> spendCode(
    PendingTokenId id,
    String code, {
    required String role,
    required Set<TokenPurpose> purposes,
    required String deviceKey,
  }) => spend(id, purposes, code, role: role, deviceKey: deviceKey);

  /// Spends the token [id] for one of [purposes] with [secret], and
  /// answers it, or null when it does not exist, has expired, belongs to
  /// another role than [role] when given, was sent for another device than
  /// [deviceKey], has spent its [maxAttempts], or the secret is wrong.
  ///
  /// The checks that need no secret come before anything is counted, so a
  /// token presented from the wrong device stays in place for its owner.
  /// Each try then reserves one attempt before its secret is compared, and
  /// the attempt that reaches [maxAttempts] removes the token when wrong.
  Future<PendingToken?> spend(
    PendingTokenId id,
    Set<TokenPurpose> purposes,
    String secret, {
    String? role,
    String? deviceKey,
  }) async {
    final token = await _reserve(
      id,
      purposes,
      role: role,
      deviceKey: deviceKey,
    );
    if (token == null || !await _matches(token, secret)) return null;
    final removed = await pendingTokenTable.where((o) => o.id.eq(id)).delete();
    if (removed case Written(value: 1)) return token;
    return null;
  }

  /// Spends the link token [link] of [purpose], `<id>.<secret>`, as
  /// [spend] does, or answers null when [link] has no identifier.
  Future<PendingToken?> spendLink(String link, TokenPurpose purpose) {
    final dot = link.indexOf('.');
    if (dot < 1) return Future.value();
    return spend(
      PendingTokenId(link.substring(0, dot)),
      {purpose},
      link.substring(dot + 1),
    );
  }

  /// Removes every token of [accountId] for one of [purposes], once what
  /// they were sent for no longer holds, such as the codes and reset links
  /// of a password just replaced; no purpose removes nothing.
  Future<void> revoke(AccountId accountId, Set<TokenPurpose> purposes) async {
    if (purposes.isEmpty) return;
    await pendingTokenTable
        .where((o) => o.accountId.eq(accountId)..purpose.isIn(purposes))
        .delete();
  }

  /// Removes the expired tokens, and answers how many.
  Future<int> sweep() async => switch (await pendingTokenTable
      .where((o) => o.expiresAt.lt(Clock.now()))
      .delete()) {
    Written(:final value) => value,
    Rejected() => 0,
  };

  /// The token [id] for one of [purposes], of [role] when given, held by
  /// [deviceKey], with one more attempt counted on it, or null when no such
  /// token is live or it has spent its [maxAttempts].
  ///
  /// The attempt is taken in the one statement that finds the token, before
  /// any secret is compared: a token takes its [maxAttempts] comparisons
  /// and no more, however many guesses arrive at once, where reading the
  /// row and counting the miss after the comparison let every guess sent
  /// together be compared before the first one counted.
  Future<PendingToken?> _reserve(
    PendingTokenId id,
    Set<TokenPurpose> purposes, {
    String? role,
    String? deviceKey,
  }) async {
    final reserved = await pendingTokenTable
        .where((o) {
          o
            ..id.eq(id)
            ..purpose.isIn(purposes)
            ..attempts.lt(maxAttempts)
            ..expiresAt.gt(Clock.now());
          if (role != null) o.role.eq(role);
          return deviceKey == null
              ? o.deviceKey.isNull()
              : o.deviceKey.eq(deviceKey);
        })
        .updateReturning((o) => o.incrementAttempts(1));
    return switch (reserved) {
      Written(value: [final token]) => token,
      _ => null,
    };
  }

  /// Counts one wrong secret on the ticket [id], and removes it at the
  /// attempt that reaches [maxAttempts].
  Future<void> _miss(PendingTokenId id) async {
    final counted = await pendingTokenTable
        .where((o) => o.id.eq(id))
        .updateReturning((o) => o.incrementAttempts(1));
    if (counted case Written(
      :final value,
    ) when value.any((token) => token.attempts >= maxAttempts)) {
      await pendingTokenTable.where((o) => o.id.eq(id)).delete();
    }
  }

  /// Whether [secret] is the secret of [token], whose attempt [_reserve]
  /// took; a wrong one that spent the last attempt removes the token.
  Future<bool> _matches(PendingToken token, String secret) async {
    if (sameDigest(token.secretHash, hmacHex(_secret, secret))) return true;
    if (token.attempts >= maxAttempts) {
      await pendingTokenTable.where((o) => o.id.eq(token.id)).delete();
    }
    return false;
  }

  /// Writes [token], and removes the tokens of the same role, purpose and
  /// address it replaces.
  ///
  /// Throws a [StateError] when the row cannot be written.
  Future<void> _replace(PendingTokenDraft token) async {
    await pendingTokenTable
        .where(
          (o) => o
            ..role.eq(token.role)
            ..purpose.eq(token.purpose)
            ..target.eq(token.target),
        )
        .delete();
    final written = await pendingTokenTable.insert(token);
    if (written case Rejected(:final refusal)) {
      throw StateError('A token could not be written: ${refusal.message}');
    }
  }

  /// [bytes] random bytes in base64url.
  static String _randomText(int bytes) =>
      encodeBase64Url(List.generate(bytes, (_) => _random.nextInt(256)));
}
