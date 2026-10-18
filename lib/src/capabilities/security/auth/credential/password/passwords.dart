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

import 'dart:async';

import 'package:scribe/src/capabilities/security/auth/account/caller_account.dart';
import 'package:scribe/src/capabilities/security/auth/account/change/account_change.dart';
import 'package:scribe/src/capabilities/security/auth/account/lifecycle/account_claim.dart';
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/contact/contact.dart';
import 'package:scribe/src/capabilities/security/auth/credential/password/acceptable_password.dart';
import 'package:scribe/src/capabilities/security/auth/limits/auth_limits.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/auth_notice.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/scope/caller.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The journal of `auth`, which names a reset link that could not be sent.
const Logger _log = Logger('auth');

/// Resetting and changing the passwords of one role.
///
/// A project reaches it through [AuthClient.passwords] and decides which
/// routes answer each call.
///
/// ```dart
/// await Auth.user.passwords.requestReset('ada@example.com');
/// final changed = await Auth.user.passwords.reset(link, 'a new long password');
/// ```
final class Passwords {
  /// The passwords of accounts of [role].
  Passwords(this.role);

  /// The role whose passwords these are.
  final AuthClient role;

  /// Sends a reset link to [email] when an account of the role holds it.
  ///
  /// The answer is the same whether the address exists or not, [Allowed]
  /// with nothing to read in it, unless a limiter refuses the request with
  /// a [Limited]: a route answers it 429, or 503 when [Limited.unavailable]
  /// says the limit could not count, with the `Retry-After` of its
  /// [Limited.retryAfter]. No link is sent when the mail cannot send it.
  ///
  /// The link is written and sent after the answer, not before it: an
  /// address an account holds would otherwise answer later than one nobody
  /// holds, by the time of a write and of a mail put in its queue, and that
  /// delay, measured over a few requests, says who has an account. Both
  /// branches answer once the account is looked up. A link that cannot be
  /// written or sent is written to the journal, never to the caller, and a
  /// server stopped in between loses it; its owner asks again.
  Future<RateDecision> requestReset(String email) async {
    final normalized = normalizeEmail(email);
    final caller = await RateLimiter.port(
      AuthLimits.resetCaller(role.name),
      AuthLimits.callerBucket(),
    );
    if (caller is Limited || normalized == null) return caller;
    final target = await RateLimiter.port(
      AuthLimits.resetTarget(role.name),
      AuthLimits.targetBucket(normalized),
    );
    if (target is Limited) return target;
    final runtime = AuthCapability.runtime;
    final account = await Contact.email.holder(role.name, normalized);
    if (account != null &&
        runtime.messages.canSend(TokenPurpose.passwordReset)) {
      unawaited(_sendResetLink(account.id, normalized));
    }
    return const Allowed(0);
  }

  /// Writes a reset link for [accountId] and sends it to [email], or writes
  /// to the journal why it could not, since nobody waits for the answer.
  Future<void> _sendResetLink(AccountId accountId, String email) async {
    final runtime = AuthCapability.runtime;
    try {
      final link = await runtime.tokens.link(
        accountId,
        role.name,
        TokenPurpose.passwordReset,
        email,
      );
      await runtime.messages.send(
        role,
        TokenPurpose.passwordReset,
        email: email,
        secret: link,
        accountId: accountId,
      );
    } on Object catch (error) {
      _log.warning(
        'password reset link not sent',
        fields: {'account': accountId, 'reason': '$error'},
      );
    }
  }

  /// Sets [password] for the account the reset [link] was sent for, closes
  /// all its sessions, and answers how it went.
  ///
  /// Following the link proved the owner of the email, so the email counts
  /// as verified from then on. When it was never proven before, the account
  /// may have been made by someone else with that address: everything it
  /// gained before is removed first, its passkeys, authenticator app,
  /// recovery codes, providers and trusted devices ([claimAccount]). A
  /// password shorter than 8 or longer than 128
  /// characters answers [ChangeRefusal.invalidInput], and one found in a
  /// leak, in a role that refuses them, [ChangeRefusal.breachedPassword];
  /// neither spends the link, so its owner picks another password. A link
  /// unknown or spent, of an account of another role, or sent to an
  /// address the account no longer holds answers
  /// [ChangeRefusal.invalidCredentials]. The sign-in codes and reset links
  /// still pending for the account stop working, its owner receives the
  /// notice [AuthNoticeKind.passwordChanged], and
  /// `AuthCapability.onPasswordChanged` is told with the method `reset`.
  ///
  /// ```dart
  /// final result = await Auth.user.passwords.reset(body.token, body.password);
  /// ```
  Future<AccountChange> reset(String link, String password) async {
    if (!isAcceptablePassword(password)) {
      return const ChangeRefused(ChangeRefusal.invalidInput);
    }
    final runtime = AuthCapability.runtime;
    if (await runtime.refusesPassword(role, password)) {
      return const ChangeRefused(ChangeRefusal.breachedPassword);
    }
    final token = await runtime.tokens.spendLink(
      link,
      TokenPurpose.passwordReset,
    );
    final accountId = token?.accountId;
    final account = accountId == null
        ? null
        : await accountTable.find(accountId);
    if (token == null ||
        account == null ||
        account.role != role.name ||
        account.email != token.target) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    final hash = await runtime.hasher.hash(password);
    if (account.emailVerifiedAt == null) await claimAccount(account.id);
    await _store(account.id, hash);
    await accountTable
        .where((o) => o.id.eq(account.id))
        .update(
          (o) => o.emailVerifiedAt(account.emailVerifiedAt ?? Clock.now()),
        );
    await runtime.sessions.revokeAll(account.id);
    await _replaced(account, 'reset');
    return const Changed();
  }

  /// Replaces the password of the account of [caller] when [current] is
  /// right, closes its other sessions, and answers how it went.
  ///
  /// A [next] password of the wrong length answers
  /// [ChangeRefusal.invalidInput], one found in a leak, in a role that
  /// refuses them, [ChangeRefusal.breachedPassword]. A wrong [current], an
  /// account without a password or a caller of another role answers
  /// [ChangeRefusal.invalidCredentials]. The limiter of the caller counts
  /// each call as a sign-in, and five wrong ones in a quarter of an hour
  /// block the account's changes, so that a stolen access token cannot be
  /// used to guess the password: each attempt is counted before [current]
  /// is checked and given back when it is right, so attempts sent at once
  /// are bounded too, and while blocked it answers
  /// [ChangeRefusal.tooManyAttempts] without checking. The sign-in codes
  /// and reset links still pending stop working, the owner receives the
  /// notice [AuthNoticeKind.passwordChanged], and
  /// `AuthCapability.onPasswordChanged` is told with the method `password`.
  ///
  /// ```dart
  /// await Auth.user.passwords.change(context.caller.account!, current: old, next: fresh);
  /// ```
  Future<AccountChange> change(
    AuthenticatedCaller caller, {
    required String current,
    required String next,
  }) async {
    if (!isAcceptablePassword(next)) {
      return const ChangeRefused(ChangeRefusal.invalidInput);
    }
    final found = await callerAccount(role, caller);
    if (found == null) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    final (account, session) = found;
    final runtime = AuthCapability.runtime;
    final limit = AuthLimits.passwordChange(role.name);
    final bucket = AuthLimits.accountBucket(account.id);
    if (await AuthLimits.firstLimited([
          (AuthLimits.signInCaller(role.name), AuthLimits.callerBucket()),
          (limit, bucket),
        ])
        case final Limited limited) {
      return ChangeRefused.limited(limited);
    }
    final stored = (await _credential(account.id))?.secret;
    if (stored == null || !await runtime.hasher.verify(current, stored)) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    await RateLimiter.refundPort(limit, bucket);
    if (await runtime.refusesPassword(role, next)) {
      return const ChangeRefused(ChangeRefusal.breachedPassword);
    }
    await _store(account.id, await runtime.hasher.hash(next));
    await runtime.sessions.revokeAll(account.id, keep: session);
    await _replaced(account, 'password');
    return const Changed();
  }

  /// Sets [password] as the password of the account of [caller], whether it
  /// had one or not, closes its other sessions, and answers how it went.
  ///
  /// An account made by a code or by Google has no password to give back
  /// to [change]; its owner sets one here instead, on a session where they
  /// proved who they are in the last ten minutes, otherwise it answers
  /// [ChangeRefusal.reauthenticationRequired]. A password of the wrong
  /// length answers [ChangeRefusal.invalidInput], one found in a leak, in a
  /// role that refuses them, [ChangeRefusal.breachedPassword]. The pending
  /// sign-in codes and reset links stop working, the owner receives the
  /// notice [AuthNoticeKind.passwordChanged], and
  /// `AuthCapability.onPasswordChanged` is told with the method
  /// `password`.
  ///
  /// ```dart
  /// await Auth.user.passwords.set(context.caller.account!, 'a long password');
  /// ```
  Future<AccountChange> set(AuthenticatedCaller caller, String password) async {
    final found = await callerAccount(role, caller);
    if (found == null) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    final (account, session) = found;
    final runtime = AuthCapability.runtime;
    if (!await runtime.sessions.isRecent(session, account.id)) {
      return const ChangeRefused(ChangeRefusal.reauthenticationRequired);
    }
    if (!isAcceptablePassword(password)) {
      return const ChangeRefused(ChangeRefusal.invalidInput);
    }
    if (await runtime.refusesPassword(role, password)) {
      return const ChangeRefused(ChangeRefusal.breachedPassword);
    }
    await _store(account.id, await runtime.hasher.hash(password));
    await runtime.sessions.revokeAll(account.id, keep: session);
    await _replaced(account, 'password');
    return const Changed();
  }

  /// Tells whom it concerns that the password of [account] was replaced by
  /// [method]: the pending codes and links stop working, the owner receives
  /// the notice, and `AuthCapability.onPasswordChanged` is told.
  Future<void> _replaced(Account account, String method) async {
    final runtime = AuthCapability.runtime;
    await runtime.tokens.revoke(account.id, _replacedByPassword);
    await runtime.messages.notify(
      role,
      account,
      AuthNoticeKind.passwordChanged,
    );
    final callbacks = AuthCapability.callbacks;
    await callbacks.tell(
      callbacks.passwordChanged,
      account.id,
      role.name,
      method,
    );
  }

  /// The tokens a new password makes pointless: the codes that confirm a
  /// sign-in with the old one, and the links that would replace it again.
  static const Set<TokenPurpose> _replacedByPassword = {
    TokenPurpose.signIn,
    TokenPurpose.passwordReset,
  };

  /// The password credential of [accountId], or null.
  Future<Credential?> _credential(AccountId accountId) => credentialTable
      .where((o) => o.accountId.eq(accountId)..provider.eq('password'))
      .one();

  /// Writes [hash] as the password of [accountId], over the one it had.
  ///
  /// Throws a [StateError] when the row cannot be written.
  Future<void> _store(AccountId accountId, String hash) async {
    final existing = await _credential(accountId);
    final credential = CredentialDraft(
      id: existing?.id ?? CredentialId(Identifier.next()),
      accountId: accountId,
      role: role.name,
      provider: 'password',
      subject: accountId,
      secret: hash,
      updatedAt: Clock.now(),
    );
    final written = await credentialTable.upsert(credential);
    if (written case Rejected(:final refusal)) {
      throw StateError('The password could not be written: ${refusal.message}');
    }
  }
}
