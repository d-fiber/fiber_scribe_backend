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
import 'package:scribe/src/capabilities/primitives/cron/cron_client.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/schedule.dart';
import 'package:scribe/src/capabilities/security/auth/account/account_callbacks.dart';
import 'package:scribe/src/capabilities/security/auth/account/account_event.dart';
import 'package:scribe/src/capabilities/security/auth/account/change/account_change.dart';
import 'package:scribe/src/capabilities/security/auth/account/change/email_proof.dart';
import 'package:scribe/src/capabilities/security/auth/account/lifecycle/account_bans.dart';
import 'package:scribe/src/capabilities/security/auth/account/lifecycle/account_deletion.dart';
import 'package:scribe/src/capabilities/security/auth/account/lifecycle/role_change.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/auth_settings.dart';
import 'package:scribe/src/capabilities/security/auth/credential/password/password_hasher.dart';
import 'package:scribe/src/capabilities/security/auth/runtime/auth_runtime.dart';
import 'package:scribe/src/capabilities/security/auth/session/token/session_tokens.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/migrations.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/http/auth/authentication.dart';
import 'package:scribe/src/http/auth/credentials.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/models/json_model.dart';
import 'package:scribe/src/types/scope/caller.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The journal of `auth`, which names the roles opened and what a sweep
/// removed.
const Logger _log = Logger('auth');

/// The accounts of the server: its roles, its sessions, and what proves a
/// caller.
///
/// A project that keeps users needs sign-up, sign-in, sessions and trusted
/// devices that hold against a guessed password or a stolen token. Kept in
/// the project's own Postgres, accounts, password hashes and sessions leave
/// with a dump of the database, which an identity service running beside
/// the server would not allow.
///
/// The ways in hang on each role, an `AuthClient` the project declares with
/// `@auth`; this class keeps what the roles share: opening, refreshing and
/// closing sessions, bans, the proof of an email, the [authentication] that
/// proves the caller of each request, the [sweep] of expired rows, and the
/// callbacks that hear what happened to an account.
///
/// A project writes none of the opening: once it declares a role, the
/// generated server calls [open] with every role and the settings of the
/// environment, before `init` and the migrations, which then create the
/// tables; adds [sweep] to the crons; and puts [authentication] around the
/// routes, so a route that sets `AllowedCaller.authenticated` admits the
/// bearer of a valid access token. A project without a role reads none of
/// the variables of `auth`.
///
/// ```dart
/// @auth
/// AuthClient user(AuthClientBuilder a) => a;
///
/// // in a route
/// final result = await Auth.user.signIn.password(email: email, password: password, device: device);
/// final tokens = await Auth.refresh(refreshToken);
///
/// // in init
/// AuthCapability.onAccountCreated((event) => Queue.welcomeEmails.push(Welcome(event.accountId)));
/// ```
abstract final class AuthCapability {
  /// What [open] built, or null before it runs and after [reset].
  static AuthRuntime? _runtime;

  /// The key pages that [useProviderKeys] set, by provider name.
  static final Map<String, Uri> _providerKeys = {};

  /// The range API of leaked passwords, which tests that serve their own
  /// leaks set, or null for Have I Been Pwned; it applies from the next
  /// [open], and [reset] puts it back to null.
  @visibleForTesting
  static Uri? breachRange;

  /// The address under which tests that answer for Apple serve its
  /// `token` and `revoke`, or null for Apple's own; it applies from the
  /// next [open], and [reset] puts it back to null.
  @visibleForTesting
  static Uri? appleBase;

  /// The callbacks given to [onAccountCreated], [onSignedIn],
  /// [onPasswordChanged], [onBanned], [onContactChanged],
  /// [onAccountDeleted] and [onRoleChanged], kept across a new [open] and
  /// forgotten by [reset].
  static final AccountCallbacks _callbacks = AccountCallbacks();

  /// Opens `auth` with [settings], for [roles], hashing passwords with
  /// [hasher], those of OWASP by default.
  ///
  /// It seals every role, registers the tables under the owner `auth`
  /// ([registerTables]), and registers [AccountEvent] with `Models`. Throws a
  /// [DuplicateDeclarationError] when two roles share a name, and a
  /// [ConfigurationError] naming the variable when a role names an OpenID
  /// Connect provider whose issuer the settings do not give.
  ///
  /// ```dart
  /// AuthCapability.open(AuthSettings.from(Environment.current), roles: [Auth.user]);
  /// ```
  static void open(
    AuthSettings settings, {
    required List<AuthClient> roles,
    PasswordHasher? hasher,
  }) {
    final byName = <String, AuthClient>{};
    for (final role in roles) {
      if (byName.containsKey(role.name)) {
        throw DuplicateDeclarationError('role', role.name);
      }
      for (final provider in role.openIdProviders) {
        if (settings.openIdOf(provider) == null) {
          throw ConfigurationError.missing(
            'OPENID_${provider.toUpperCase().replaceAll('-', '_')}_ISSUER',
          );
        }
      }
      byName[role.name] = role..seal();
    }
    _runtime?.close();
    _runtime = AuthRuntime(
      settings,
      roles: byName,
      hasher: hasher ?? PasswordHasher(),
      providerKeys: _providerKeys,
      breachRange: breachRange,
      appleBase: appleBase,
    );
    Models.register<AccountEvent>(AccountEvent.fromJson);
    registerTables();
    _log.info('opened', fields: {'roles': byName.keys.toList()});
  }

  /// Registers the nine tables of the accounts, `__accounts__` and the
  /// tables beside it, under the owner `auth`, once.
  ///
  /// The tables are no migration: `DatabaseCapability.migrate` creates
  /// them at each start, before the migrations of the project, with
  /// statements of the kit that leave a database holding them as it is.
  /// Every one of them is then compared with the database, the second
  /// factors and the passkeys included, so a table that drifted from its
  /// declaration stops the start instead of failing a sign-in later.
  /// The opening of this capability calls it, and so does the database
  /// program of `scribe_cli`. A second call does nothing.
  ///
  /// ```dart
  /// AuthCapability.registerTables();
  /// ```
  static void registerTables() => Migrations.registerOwn(
    'auth',
    tables: [
      accountTable.schema,
      credentialTable.schema,
      banTable.schema,
      deviceTable.schema,
      sessionTable.schema,
      pendingTokenTable.schema,
      accountTotpTable.schema,
      recoveryCodeTable.schema,
      passkeyTable.schema,
    ],
  );

  /// The periodic task that removes expired tokens, sessions and bans,
  /// every hour, named `auth-sweep`.
  ///
  /// None of it is needed for correctness, since an expired row is refused
  /// on its date; it keeps the tables from growing. The generated server
  /// adds it to the crons of the project once `auth` is open.
  static final CronClient sweep = CronClientBuilder('auth-sweep')
    ..schedule(Schedule.every(const Duration(hours: 1)))
    ..run((_) => _sweep());

  /// The middleware that proves the caller of each request by its
  /// `Authorization: Bearer` access token, which the generated server puts
  /// around the routes once `auth` is open.
  ///
  /// A request without a bearer token passes as it came, anonymous, so a
  /// route open to anyone still answers it, and a route that sets
  /// `AllowedCaller.authenticated` refuses it with a 401. A token that
  /// [callerOf] does not accept is answered 401 and charged to the address
  /// as a failed proof; one it accepts records its `AuthenticatedCaller` in
  /// the scope of the request, where the owner filter of the tables and
  /// `context.caller` read it. The header belongs to `auth` from then on: a
  /// middleware of the project that reads another bearer token would never
  /// see it.
  static Middleware authentication() =>
      bearerAuthentication<AuthenticatedCaller>(
        authenticator: (context, token) => callerOf(token),
        applies: (context) async => BearerToken.of(context.request) != null,
      );

  /// The caller the access token [token] proves, or null when it proves
  /// nothing.
  ///
  /// Any failure, a bad signature, an expired token, an undeclared role or
  /// a revoked session, answers null without saying why. Whether the
  /// session still exists is read at most once every ten seconds per
  /// session and instance, which bounds how long a revoked session's
  /// tokens keep working.
  static Future<AuthenticatedCaller?> callerOf(String token) async {
    final runtime = AuthCapability.runtime;
    final access = runtime.sessions.verify(token);
    if (access == null || !runtime.roles.containsKey(access.role)) return null;
    if (!await runtime.sessions.isAlive(access.sessionId)) return null;
    return AuthenticatedCaller(
      id: access.accountId,
      role: access.role,
      sessionId: access.sessionId,
      expiresAt: access.expiresAt,
    );
  }

  /// New tokens for the refresh token [refreshToken], or null when it
  /// opens nothing.
  ///
  /// It answers null for an unknown or expired session, for an account
  /// gone, of a role no longer declared, or banned now. A refresh token
  /// stolen and replayed revokes its whole session.
  ///
  /// ```dart
  /// final tokens = await AuthCapability.refresh(body.refreshToken);
  /// ```
  static Future<SessionTokens?> refresh(String refreshToken) {
    final runtime = AuthCapability.runtime;
    return runtime.sessions.refresh(refreshToken, (accountId) async {
      final account = await accountTable.find(accountId);
      if (account == null || !runtime.roles.containsKey(account.role)) {
        return null;
      }
      final ban = await banTable.find(accountId);
      return ban != null && banHoldsNow(ban) ? null : account.role;
    });
  }

  /// Closes the session [sessionId]; its access tokens stop being accepted
  /// within ten seconds on every instance.
  static Future<void> signOut(SessionId sessionId) =>
      AuthCapability.runtime.sessions.revoke(sessionId);

  /// Closes every session of [accountId].
  static Future<void> signOutEverywhere(AccountId accountId) =>
      AuthCapability.runtime.sessions.revokeAll(accountId);

  /// Bans [accountId] for [reason], until [until] or for good, and closes
  /// its sessions.
  ///
  /// A new ban replaces the one in force, and tells [onBanned]. Throws a
  /// [StateError] when the ban cannot be written.
  ///
  /// ```dart
  /// await AuthCapability.ban(accountId, reason: 'fraud', until: Clock.now().add(const Duration(days: 7)));
  /// ```
  static Future<void> ban(
    AccountId accountId, {
    required String reason,
    DateTime? until,
  }) => banAccount(accountId, reason: reason, until: until);

  /// Lifts the ban of [accountId].
  static Future<void> unban(AccountId accountId) => liftBan(accountId);

  /// Moves [accountId] to [role], such as a customer who joins the staff,
  /// closes every session of the account, and tells [onRoleChanged].
  ///
  /// A role is written in every access token, so a session opened in the
  /// old role would keep its rights, and would never have met the second
  /// factor the new role may require: every session closes, within ten
  /// seconds on every instance, and the next sign-in passes through the
  /// rules of [role], its admission, its devices and its `requireMfa`,
  /// which asks an account without an authenticator app to add one before
  /// any session opens. The account keeps its password, its identities at
  /// providers, its devices, its app and its passkeys; its pending codes
  /// and links, made for the old role, are removed.
  ///
  /// The account, its credentials and its sessions change in one
  /// transaction, conditioned on the role read first, so two moves at once
  /// leave the account in one role or the other. It answers [Changed];
  /// `ChangeRefused(ChangeRefusal.invalidInput)` for an account that does
  /// not exist or is already in [role]; and
  /// `ChangeRefused(ChangeRefusal.unavailable)`, changing nothing, when an
  /// account of [role] already holds its email, its phone or its identity
  /// at a provider, since each is unique within a role. It asks no proof,
  /// like [ban]: a back office calls it behind its own checks, and the
  /// line `role changed` of the journal, with the account and both roles,
  /// keeps the trace. Throws an [ArgumentError] for a role [open] was not
  /// given.
  ///
  /// ```dart
  /// final result = await AuthCapability.changeRole(AccountId(id), Auth.admin);
  /// if (result case ChangeRefused(reason: ChangeRefusal.unavailable)) {
  ///   // the staff already has an account with this email
  /// }
  /// ```
  static Future<AccountChange> changeRole(
    AccountId accountId,
    AuthClient role,
  ) => moveToRole(accountId, role);

  /// Deletes [accountId], with its credentials, devices, sessions, bans
  /// and pending tokens, tells [onAccountDeleted], and answers whether it
  /// existed.
  ///
  /// Its sessions are closed first, so its access tokens stop working
  /// within ten seconds. It asks no proof: the owner of an account deletes
  /// it through `Auth.user.account.delete`, which asks a recent one, and a
  /// back office calls this behind its own checks. The rows the project
  /// keeps for the account are removed by the project, from the callback.
  ///
  /// An account linked to Apple has the person's authorization revoked at
  /// Apple once its rows are gone, with the refresh token its sign-in
  /// kept. A revocation that fails, or an account linked before the
  /// project set a key of Sign in with Apple, deletes the account all the
  /// same and writes a warning naming it, for someone to revoke by hand.
  ///
  /// ```dart
  /// await AuthCapability.deleteAccount(AccountId(id));
  /// ```
  static Future<bool> deleteAccount(AccountId accountId) =>
      deleteAccountOf(accountId);

  /// Sends [accountId] a link that proves its email, and answers whether
  /// one was sent.
  ///
  /// Nothing is sent, and it answers false, when the mail cannot send a
  /// link, when the account has no email, when its email is already
  /// proved, when its role is no longer declared, or when three links went
  /// to the account in the last quarter of an hour, so that a route which
  /// exposes it cannot flood an inbox. Only the last link sent works.
  static Future<bool> requestEmailVerification(AccountId accountId) =>
      sendEmailProof(accountId);

  /// Spends the email link [link], and answers whether it proved an email.
  ///
  /// A link proves the address it was sent to: once the account holds
  /// another one, the link is spent and proves nothing.
  static Future<bool> verifyEmail(String link) => spendEmailProof(link);

  /// Runs [callback] each time a sign-up creates an account, with a
  /// password or through Google or Apple, once the account and its first
  /// session are written.
  ///
  /// The session that comes with it does not also run [onSignedIn]. A
  /// callback runs in the process that served the sign-up, after the ones
  /// given before it; one that throws is logged as `callback failed` and
  /// the person stays signed up. A reaction that must survive a restart
  /// pushes the event to a queue of the project, which tries it again.
  ///
  /// ```dart
  /// AuthCapability.onAccountCreated((event) => Queue.welcomeEmails.push(Welcome(event.accountId)));
  /// ```
  static void onAccountCreated(
    Future<void> Function(AccountEvent event) callback,
  ) => _callbacks.created.add(callback);

  /// Runs [callback] each time a session opens for an existing account,
  /// as [onAccountCreated] says.
  static void onSignedIn(Future<void> Function(AccountEvent event) callback) =>
      _callbacks.signedIn.add(callback);

  /// Runs [callback] each time a password is replaced, by a reset link
  /// (method `reset`) or by its owner (method `password`), as
  /// [onAccountCreated] says.
  static void onPasswordChanged(
    Future<void> Function(AccountEvent event) callback,
  ) => _callbacks.passwordChanged.add(callback);

  /// Runs [callback] each time an account is banned and its sessions
  /// closed, as [onAccountCreated] says.
  static void onBanned(Future<void> Function(AccountEvent event) callback) =>
      _callbacks.banned.add(callback);

  /// Runs [callback] each time the owner of an account replaces its email
  /// (method `email`) or its phone (method `phone`), as [onAccountCreated]
  /// says.
  static void onContactChanged(
    Future<void> Function(AccountEvent event) callback,
  ) => _callbacks.contactChanged.add(callback);

  /// Runs [callback] each time an account is deleted (method `delete`),
  /// once its rows of `auth` are gone, as [onAccountCreated] says; the
  /// project removes its own rows of the account there.
  ///
  /// ```dart
  /// AuthCapability.onAccountDeleted((event) => Queue.erasures.push(Erasure(event.accountId)));
  /// ```
  static void onAccountDeleted(
    Future<void> Function(AccountEvent event) callback,
  ) => _callbacks.deleted.add(callback);

  /// Runs [callback] each time [changeRole] moves an account to another
  /// role (method `role`), its sessions closed, as [onAccountCreated]
  /// says; the event names the new role and the one left
  /// (`AccountEvent.previousRole`).
  ///
  /// ```dart
  /// AuthCapability.onRoleChanged((event) => Queue.audit.push(event));
  /// ```
  static void onRoleChanged(
    Future<void> Function(AccountEvent event) callback,
  ) => _callbacks.roleChanged.add(callback);

  /// The callbacks of the accounts, which the flows tell once their work
  /// is written.
  @internal
  static AccountCallbacks get callbacks => _callbacks;

  /// Points the provider named [name] at the keys published at [keys],
  /// for tests that sign their own identity tokens; it applies to the
  /// first verification of that provider from then on.
  @visibleForTesting
  static void useProviderKeys(String name, Uri keys) =>
      _providerKeys[name] = keys;

  /// Closes the HTTP clients that fetch the keys of Google and Apple and
  /// check leaked passwords; nothing before [open].
  ///
  /// `closeOnSignal` calls it with the other services.
  static void close() => _runtime?.close();

  /// Forgets everything opened, the callbacks, the key pages of
  /// [useProviderKeys], the range of [breachRange] and the address of
  /// [appleBase], for tests.
  @visibleForTesting
  static void reset() {
    _runtime?.close();
    _runtime = null;
    _providerKeys.clear();
    breachRange = null;
    appleBase = null;
    _callbacks.clear();
  }

  /// The services of the flows, once opened.
  ///
  /// Throws a [BindingError] before [open].
  @internal
  static AuthRuntime get runtime =>
      _runtime ?? (throw BindingError('auth', 'AuthCapability.open'));

  /// The work of [sweep]: removes the expired tokens, sessions and bans,
  /// and writes how many.
  static Future<void> _sweep() async {
    final runtime = AuthCapability.runtime;
    final tokens = await runtime.tokens.sweep();
    final sessions = await runtime.sessions.sweep();
    final bans = await banTable.where((o) => o.until.lt(Clock.now())).delete();
    _log.info(
      'swept',
      fields: {
        'tokens': tokens,
        'sessions': sessions,
        'bans': switch (bans) {
          Written(:final value) => value,
          Rejected() => 0,
        },
      },
    );
  }
}
