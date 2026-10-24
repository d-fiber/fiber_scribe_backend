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
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/digests.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:scribe/src/capabilities/security/auth/session/token/access_token.dart';
import 'package:scribe/src/capabilities/security/auth/session/token/session_keys.dart';
import 'package:scribe/src/capabilities/security/auth/session/token/session_tokens.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/scope/request_scope.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The journal of `auth`, which names a session closed because one of its
/// old refresh tokens came back.
const Logger _log = Logger('auth');

/// The open sessions: issued at sign-in, refreshed, listed, revoked.
///
/// `AuthCapability.open` builds one for the server, and every flow that
/// opens a session goes through it.
///
/// A session has two tokens. The access token is short, fifteen minutes,
/// and checked without the database. The refresh token is long, thirty days
/// renewed at each use, and only its SHA-256 is stored; it reads
/// `<session>.<secret>`.
///
/// **Each refresh turns the secret**, and the next secret is derived from
/// the current one with HMAC under a key of the session secret, rather than
/// drawn at random, so the secrets of a session form a chain. A client that
/// retries a refresh whose answer it lost presents the previous secret
/// again: within [retryGrace], the same next secret is derived and
/// answered, without storing it anywhere. Any older secret of the chain
/// that comes back, up to [reuseDepth] turns old, means that two parties
/// hold the session, one of them a thief, and the whole session is
/// revoked. Following the chain forward is what proves the secret is an
/// old one of this session: a made-up secret leads nowhere, so knowing a
/// session identifier is not enough to close someone's session.
///
/// ```dart
/// final sessions = Sessions(SessionKeys(settings.sessionSecret));
/// final tokens = await sessions.open(accountId: account.id, role: 'user');
/// await sessions.refresh(tokens.refreshToken, (id) async => 'user');
/// ```
final class Sessions {
  /// Sessions signed and chained with [keys].
  Sessions(this.keys);

  /// How long an access token is accepted.
  static const Duration accessLifetime = Duration(minutes: 15);

  /// How long a refresh token is accepted after its last use.
  static const Duration refreshLifetime = Duration(days: 30);

  /// How long after a refresh the previous secret still answers the same.
  static const Duration retryGrace = Duration(seconds: 15);

  /// How many turns back an old refresh secret is still recognised as one
  /// of its session, and revokes it.
  ///
  /// A client refreshes every quarter of an hour of use, so sixty-four
  /// turns cover two days of continuous use; following them costs
  /// sixty-four HMACs, a few tens of microseconds.
  static const int reuseDepth = 64;

  /// How long this instance trusts that a session it checked still exists.
  ///
  /// It bounds the delay between a revocation and the moment this instance
  /// refuses the session's access tokens, in exchange for one query per
  /// session every ten seconds instead of one per call.
  static const Duration checkLifetime = Duration(seconds: 10);

  /// The most sessions [of] answers for one account.
  static const int listed = 100;

  /// How long after its owner last proved who they are a session may make
  /// a sensitive change, such as replacing the email or deleting the
  /// account.
  ///
  /// A session lives for weeks on a phone left unlocked on a table; a
  /// change that hands the account to someone else asks for a proof of the
  /// last minutes, a sign-in or a reauthentication.
  static const Duration recentProof = Duration(minutes: 10);

  /// The most sessions this instance remembers as alive before it forgets
  /// them all and starts over.
  static const int _maxAlive = 100000;

  /// The source of the refresh secrets, drawn from the system.
  static final Random _random = Random.secure();

  /// The keys that sign access tokens and chain refresh secrets.
  final SessionKeys keys;

  /// When this instance last found each session alive, [_maxAlive] entries
  /// at most.
  final Map<SessionId, DateTime> _alive = {};

  /// Opens a session for [accountId] of [role], on [deviceId] when known.
  ///
  /// [deviceToken] is handed back in the tokens, for the client to keep.
  /// The session records the address and the user agent of the request in
  /// progress, and the time of the sign-in as its last proof. Inside the
  /// transaction of a sign-up, it disappears with the account if the
  /// sign-up fails. Throws a [StateError] when the row cannot be written.
  Future<SessionTokens> open({
    required AccountId accountId,
    required String role,
    DeviceId? deviceId,
    String? deviceToken,
  }) async {
    final id = SessionId(Identifier.next());
    final secret = encodeBase64Url(
      List.generate(32, (_) => _random.nextInt(256)),
    );
    final now = Clock.now();
    final scope = RequestScope.current;
    final inserted = await sessionTable.insert(
      SessionDraft(
        id: id,
        accountId: accountId,
        deviceId: deviceId,
        refreshHash: sha256Hex(secret),
        createdAt: now,
        authenticatedAt: now,
        refreshedAt: now,
        expiresAt: now.add(refreshLifetime),
        ip: scope?.ip,
        userAgent: scope?.userAgent,
      ),
    );
    if (inserted case Rejected(:final refusal)) {
      throw StateError('A session could not be written: ${refusal.message}');
    }
    return _tokens(accountId, role, id, secret, now, deviceToken);
  }

  /// New tokens for the refresh token [presented], or null when it opens
  /// nothing.
  ///
  /// [roleOf] gives the current role of the account, or null to refuse it,
  /// so that a token never carries a role the account no longer has. Two
  /// refreshes at once are settled by an update conditioned on the current
  /// hash: one turns the secret, the other is answered as a retry. An old
  /// secret of the session revokes it, as the class says.
  ///
  /// A token whose session part is not an identifier scribe writes answers
  /// null before any query, as a token that names no session, rather than
  /// reaching Postgres, which refuses such a text as a `uuid`:
  ///
  /// ```dart
  /// await sessions.refresh('0199.secret', roleOf); // null
  /// ```
  Future<SessionTokens?> refresh(
    String presented,
    Future<String?> Function(AccountId accountId) roleOf,
  ) async {
    final dot = presented.indexOf('.');
    if (dot < 1) return null;
    final id = SessionId(presented.substring(0, dot));
    if (!Identifier.isValid(id)) return null;
    final secret = presented.substring(dot + 1);
    final now = Clock.now();
    for (var attempt = 0; attempt < 2; attempt++) {
      final session = await sessionTable.find(id);
      if (session == null || !now.isBefore(session.expiresAt)) return null;
      final role = await roleOf(session.accountId);
      if (role == null) return null;
      final hash = sha256Hex(secret);
      if (sameDigest(session.refreshHash, hash)) {
        final next = _next(secret);
        final turned = await sessionTable
            .where((o) => o.id.eq(id)..refreshHash.eq(hash))
            .update(
              (o) => o.refreshHash(sha256Hex(next))
                ..refreshedAt(now)
                ..expiresAt(now.add(refreshLifetime)),
            );
        if (turned case Written(value: 1)) {
          _alive[id] = now;
          return _tokens(session.accountId, role, id, next, now, null);
        }
        continue;
      }
      final turns = _turnsBehind(secret, session.refreshHash);
      if (turns == 1 && now.difference(session.refreshedAt) <= retryGrace) {
        return _tokens(
          session.accountId,
          role,
          id,
          _next(secret),
          session.refreshedAt,
          null,
        );
      }
      if (turns != null) {
        _log.warning(
          'refresh token reused, session revoked',
          fields: {'account': session.accountId, 'turns': turns},
        );
        await revoke(id);
      }
      return null;
    }
    return null;
  }

  /// The sessions of [accountId], the most recently refreshed first,
  /// [listed] at most.
  Future<List<Session>> of(AccountId accountId) => sessionTable
      .where((o) => o.accountId.eq(accountId))
      .order((o) => o.refreshedAt, descending: true)
      .limit(listed)
      .get();

  /// Whether the session [id] of [accountId] is open and its owner proved
  /// who they are on it within [recentProof].
  Future<bool> isRecent(SessionId id, AccountId accountId) async {
    final session = await sessionTable
        .where((o) => o.id.eq(id)..accountId.eq(accountId))
        .one();
    final now = Clock.now();
    return session != null &&
        now.isBefore(session.expiresAt) &&
        now.difference(session.authenticatedAt) <= recentProof;
  }

  /// Records that the owner of the session [id] proved who they are now.
  Future<void> reauthenticated(SessionId id) async {
    await sessionTable
        .where((o) => o.id.eq(id))
        .update((o) => o.authenticatedAt(Clock.now()));
  }

  /// Removes the session [id]; its access tokens stop being accepted within
  /// [checkLifetime] on every instance.
  ///
  /// An [id] that is not an identifier scribe writes, such as one a client
  /// sent to `AuthCapability.signOut`, names no session and removes
  /// nothing, without a query.
  Future<void> revoke(SessionId id) async {
    if (!Identifier.isValid(id)) return;
    _alive.remove(id);
    await sessionTable.where((o) => o.id.eq(id)).delete();
  }

  /// Removes the session [id] when it belongs to [accountId], and answers
  /// whether it did.
  ///
  /// An [id] that is not an identifier scribe writes, such as one a route
  /// read from its request, answers false without a query.
  Future<bool> revokeOf(AccountId accountId, SessionId id) async {
    if (!Identifier.isValid(id)) return false;
    _alive.remove(id);
    return switch (await sessionTable
        .where((o) => o.id.eq(id)..accountId.eq(accountId))
        .delete()) {
      Written(:final value) => value > 0,
      Rejected() => false,
    };
  }

  /// Removes every session of [accountId], but [keep] when given.
  Future<void> revokeAll(AccountId accountId, {SessionId? keep}) async {
    _alive.clear();
    await sessionTable.where((o) {
      o.accountId.eq(accountId);
      if (keep != null) o.id.neq(keep);
      return o;
    }).delete();
  }

  /// Removes the sessions of [accountId] opened on [deviceId].
  ///
  /// Only the sessions of [accountId] go: a device identifier sent by a
  /// client, which names another account's device, closes nothing of that
  /// account. Identifiers that are not ones scribe writes remove nothing,
  /// without a query.
  Future<void> revokeDevice(AccountId accountId, DeviceId deviceId) async {
    if (!Identifier.isValid(accountId) || !Identifier.isValid(deviceId)) {
      return;
    }
    _alive.clear();
    await sessionTable
        .where((o) => o.accountId.eq(accountId)..deviceId.eq(deviceId))
        .delete();
  }

  /// The access token [text] proves, when one of [keys] signed it and it
  /// has not expired, or null.
  AccessToken? verify(String text) => AccessToken.verify(text, keys);

  /// Whether the session [id] still exists, checked at most once every
  /// [checkLifetime] on this instance.
  Future<bool> isAlive(SessionId id) async {
    final now = Clock.now();
    final checked = _alive[id];
    if (checked != null && now.difference(checked) < checkLifetime) return true;
    final session = await sessionTable.find(id);
    if (session == null || !now.isBefore(session.expiresAt)) {
      _alive.remove(id);
      return false;
    }
    if (_alive.length > _maxAlive) _alive.clear();
    _alive[id] = now;
    return true;
  }

  /// Removes the sessions whose refresh token has expired, and answers how
  /// many.
  Future<int> sweep() async => switch (await sessionTable
      .where((o) => o.expiresAt.lt(Clock.now()))
      .delete()) {
    Written(:final value) => value,
    Rejected() => 0,
  };

  /// The tokens of session [id] with refresh [secret], whose refresh
  /// lifetime counts [from] its last turn.
  SessionTokens _tokens(
    AccountId accountId,
    String role,
    SessionId id,
    String secret,
    DateTime from,
    String? deviceToken,
  ) {
    final accessExpiresAt = DateTime.fromMillisecondsSinceEpoch(
      (Clock.now().add(accessLifetime).millisecondsSinceEpoch ~/ 1000) * 1000,
      isUtc: true,
    );
    return SessionTokens(
      accountId: accountId,
      sessionId: id,
      accessToken: AccessToken(
        accountId: accountId,
        role: role,
        sessionId: id,
        expiresAt: accessExpiresAt,
      ).sign(keys.signing),
      accessExpiresAt: accessExpiresAt,
      refreshToken: '$id.$secret',
      refreshExpiresAt: from.add(refreshLifetime),
      deviceToken: deviceToken,
    );
  }

  /// How many turns of the chain lead from [secret] to the secret whose
  /// digest is [current], up to [reuseDepth], or null when none does.
  int? _turnsBehind(String secret, String? current) {
    var walked = secret;
    for (var turns = 1; turns <= reuseDepth; turns++) {
      walked = _next(walked);
      if (sameDigest(current, sha256Hex(walked))) return turns;
    }
    return null;
  }

  /// The refresh secret that follows [secret], derived with the refresh
  /// key so that a retry derives the same one.
  String _next(String secret) => encodeBase64Url(
    Hmac(sha256, keys.refresh).convert(utf8.encode(secret)).bytes,
  );
}
