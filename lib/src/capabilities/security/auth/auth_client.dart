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
import 'package:scribe/src/capabilities/messages/smtp/smtp_client.dart';
import 'package:scribe/src/capabilities/security/auth/account/admission.dart';
import 'package:scribe/src/capabilities/security/auth/account/change/account_changes.dart';
import 'package:scribe/src/capabilities/security/auth/credential/mfa/role_mfa.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/role_passkeys.dart';
import 'package:scribe/src/capabilities/security/auth/credential/password/passwords.dart';
import 'package:scribe/src/capabilities/security/auth/device/role_devices.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/auth_emails.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/auth_mail.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/auth_notice.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/notice_emails.dart';
import 'package:scribe/src/capabilities/security/auth/message/sms/auth_sms.dart';
import 'package:scribe/src/capabilities/security/auth/session/reauthentication.dart';
import 'package:scribe/src/capabilities/security/auth/session/role_sessions.dart';
import 'package:scribe/src/capabilities/security/auth/sign_in/sign_in.dart';
import 'package:scribe/src/capabilities/security/auth/sign_up/sign_up.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/capabilities/shared/declaration_seal.dart';
import 'package:scribe/src/capabilities/shared/name_rule.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/scope/caller.dart';
import 'package:scribe/src/types/scope/request_scope.dart';
import 'package:scribe/src/types/values/identifier.dart';

part 'auth_client_builder.dart';

/// A kind of account the project declares, such as `user` or `admin`: the
/// ways into it, the ways to create one, its passwords and its devices.
///
/// A project has people who sign in through different doors, with their
/// own rows to write at sign-up and their own conditions to enter. A role
/// carries those as functions, so every role is signed in, signed up and
/// refused by the same code of scribe, which the project never rewrites.
///
/// Its name travels in the access token, so two roles cannot share one, and
/// an account of a role the server does not declare neither signs in nor
/// has its access tokens accepted. A role mounts no route: it exposes
/// [signIn], [signUp], [passwords], [devices], [sessions], [reauthenticate],
/// [account], [mfa] and [passkeys], and the project decides where they
/// answer.
///
/// A project declares it as a top-level function annotated `@auth`, whose
/// name, in kebab case, names the role, and which configures an
/// [AuthClientBuilder] by cascade: the generator of `scribe_cli` writes
/// `Auth.user` in `lib/gen/capabilities/auth.dart`, typed by the return of
/// the function, and the generated server gives every role to
/// `AuthCapability.open`, which turns `auth` on.
///
/// ```dart
/// @auth
/// AuthClient user(AuthClientBuilder a) => a
///   ..onSignUp((account, fields) async {
///     await Database.profiles.insert(ProfileDraft(firstName: fields['first_name']! as String));
///   });
///
/// final result = await Auth.user.signIn.password(
///   email: 'ada@example.com',
///   password: 'a long password',
///   device: DeviceProof('device-0001'),
/// );
/// ```
final class AuthClient {
  /// A role named [name], which only [AuthClientBuilder.new] builds.
  ///
  /// Throws an [ArgumentError] for a name that is not 2 to 32 lowercase
  /// letters, digits or dashes starting with a letter: the name is written
  /// in every access token and every account of the role.
  AuthClient._(String name) : name = _name.check(name);

  /// The rule of a name: 2 to 32 lowercase letters, digits or dashes,
  /// starting with a letter.
  static const NameRule _name = NameRule(min: 2, max: 32);

  /// The name of the role, unique in the project, stored in each of its
  /// accounts.
  ///
  /// It must stay the same from one version to the next: the accounts of a
  /// renamed role no longer sign in.
  final String name;

  /// The rows of the project for a new account, given to
  /// [AuthClientBuilder.onSignUp], or null when a sign-up writes none.
  Future<void> Function(Account account, Map<String, Object?> fields)?
  _onSignUp;

  /// The condition of a session, given to [AuthClientBuilder.admits], or
  /// null when every account enters.
  Future<Admission> Function(Account account)? _admits;

  /// Whether [AuthClientBuilder.trustNewDevices] turned the device
  /// challenge off.
  bool _trustsNewDevices = false;

  /// Whether [AuthClientBuilder.requireVerifiedEmail] asked a sign-up by
  /// password to prove its address before the account is created.
  bool _verifiesEmailFirst = false;

  /// The templates given to [AuthClientBuilder.emails], by purpose, which
  /// replace those of scribe.
  final Map<TokenPurpose, SmtpClient<AuthMail>> _emails = {};

  /// The templates given to [AuthClientBuilder.notices], by kind, which
  /// replace those of scribe.
  final Map<AuthNoticeKind, SmtpClient<AuthNotice>> _notices = {};

  /// Whether [AuthClientBuilder.rejectBreachedPasswords] refuses the
  /// passwords found in a leak.
  bool _rejectsBreached = false;

  /// Whether [AuthClientBuilder.requireMfa] asks every session for a
  /// second factor.
  bool _requiresMfa = false;

  /// The name authenticator apps show for this role, given to
  /// [AuthClientBuilder.totpIssuer], or null for the host of `PUBLIC_URL`.
  String? _totpIssuer;

  /// The notices muted with [AuthClientBuilder.muteNotice].
  final Set<AuthNoticeKind> _muted = {};

  /// The prefixes given to [AuthClientBuilder.phonePrefix], the numbers
  /// this role signs in by SMS; none turns the SMS of the role off.
  final List<String> _phonePrefixes = [];

  /// The SMS this role may send in an hour, set by
  /// [AuthClientBuilder.smsPerHour], or null for [defaultSmsPerHour].
  int? _smsPerHour;

  /// The words of the SMS, given to [AuthClientBuilder.smsText], or null
  /// for `AuthSms.defaultText`.
  String Function(AuthSms sms)? _smsText;

  /// The OpenID Connect providers named with [AuthClientBuilder.openId],
  /// the ones this role signs in through besides Google and Apple.
  final Set<String> _openIds = {};

  /// The SMS a role sends in an hour at most when it gives no other
  /// figure.
  static const int defaultSmsPerHour = 300;

  /// The guard that refuses a setting given twice, or after
  /// `AuthCapability.open` read this role.
  late final DeclarationSeal _seal = DeclarationSeal(
    'role',
    name,
    sealed: 'is already open',
    until: 'AuthCapability.open',
  );

  /// The ways into an account of this role.
  late final SignIn signIn = SignIn(this);

  /// The ways to create an account of this role.
  late final SignUp signUp = SignUp(this);

  /// Resetting and changing passwords of this role.
  late final Passwords passwords = Passwords(this);

  /// The devices of the accounts of this role.
  late final RoleDevices devices = RoleDevices(this);

  /// The open sessions of the accounts of this role.
  late final RoleSessions sessions = RoleSessions(this);

  /// The proof asked again of the owner of a session before a sensitive
  /// change.
  late final Reauthentication reauthenticate = Reauthentication(this);

  /// What the owner of an account of this role changes about it: its
  /// email, its phone, its existence.
  late final AccountChanges account = AccountChanges(this);

  /// The authenticator apps of the accounts of this role.
  late final RoleMfa mfa = RoleMfa(this);

  /// The passkeys of the accounts of this role.
  late final RolePasskeys passkeys = RolePasskeys(this);

  /// Runs the function of [AuthClientBuilder.onSignUp] for [account], with
  /// [fields], as that account, the request identifier, address and user
  /// agent of the sign-up kept.
  ///
  /// It runs inside the transaction that creates the account: an owned
  /// table of the project gets the account as the owner of what it writes,
  /// as for any request of the account, with no step past the owner
  /// filter.
  @internal
  Future<void> signedUp(Account account, Map<String, Object?> fields) async {
    final write = _onSignUp;
    if (write == null) return;
    final current = RequestScope.current;
    final scope = RequestScope(
      requestId: current?.requestId ?? Identifier.next(),
      ip: current?.ip,
      userAgent: current?.userAgent,
    )..identify(AuthenticatedCaller(id: account.id, role: account.role));
    await RequestScope.run(scope, () => write(account, fields));
  }

  /// Whether a session may open for [account], as
  /// [AuthClientBuilder.admits] answers; [Admitted] without it.
  @internal
  Future<Admission> admission(Account account) async =>
      await _admits?.call(account) ?? const Admitted();

  /// Whether a device not trusted yet must confirm a code by email, true
  /// unless [AuthClientBuilder.trustNewDevices] was called.
  @internal
  bool get challengesNewDevices => !_trustsNewDevices;

  /// Whether a sign-up by password proves its address with a code before
  /// the account is created, as [AuthClientBuilder.requireVerifiedEmail]
  /// asks.
  @internal
  bool get verifiesEmailFirst => _verifiesEmailFirst;

  /// Whether this role signs in the number [phone], in the form E.164, by
  /// SMS: it starts with a prefix given to [AuthClientBuilder.phonePrefix].
  @internal
  bool acceptsPhone(String phone) => _phonePrefixes.any(phone.startsWith);

  /// The SMS this role sends in an hour at most, all numbers together.
  @internal
  int get smsHourlyLimit => _smsPerHour ?? defaultSmsPerHour;

  /// The words of [sms] for this role: those of
  /// [AuthClientBuilder.smsText], or scribe's.
  @internal
  String smsTextOf(AuthSms sms) => (_smsText ?? AuthSms.defaultText)(sms);

  /// The template that writes the email of [purpose] for this role: the
  /// one given to [AuthClientBuilder.emails], or scribe's.
  ///
  /// Throws a [StateError] for a purpose that goes by SMS.
  @internal
  SmtpClient<AuthMail> emailOf(TokenPurpose purpose) =>
      _emails[purpose] ?? scribeEmailOf(purpose);

  /// The template that writes the notice of [kind] for this role: the one
  /// given to [AuthClientBuilder.notices], or scribe's.
  @internal
  SmtpClient<AuthNotice> noticeOf(AuthNoticeKind kind) =>
      _notices[kind] ?? scribeNoticeOf(kind);

  /// Whether every session of this role needs a second factor, as
  /// [AuthClientBuilder.requireMfa] asks.
  @internal
  bool get requiresMfa => _requiresMfa;

  /// The name authenticator apps show for this role, given to
  /// [AuthClientBuilder.totpIssuer], or null.
  @internal
  String? get issuerName => _totpIssuer;

  /// Whether a new password of this role is checked against the leaks of
  /// other services, as [AuthClientBuilder.rejectBreachedPasswords] asks.
  @internal
  bool get rejectsBreachedPasswords => _rejectsBreached;

  /// Whether the notice of [kind] is sent for this role, true unless
  /// [AuthClientBuilder.muteNotice] muted it.
  @internal
  bool sendsNotice(AuthNoticeKind kind) => !_muted.contains(kind);

  /// The OpenID Connect providers this role signs in through, by the names
  /// given to [AuthClientBuilder.openId].
  @internal
  Set<String> get openIdProviders => Set.unmodifiable(_openIds);

  /// Refuses any setting written from now on, which the flows have read.
  @internal
  void seal() => _seal.seal();
}
