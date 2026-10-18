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

part of 'auth_client.dart';

/// The settings of a role, which its declaration writes by cascade before
/// `AuthCapability.open` reads them, none required.
///
/// What a role writes at sign-up and whom it lets in belong to its
/// declaration, written once where the role is named, not to the route that
/// signs someone in: a condition changed at run time would hold on one
/// instance and not on the others. The declaring function receives this
/// builder and returns it as the [AuthClient] it is, so the member the
/// generator writes, typed by that return, signs in and offers none of the
/// settings.
///
/// | Setting | Default | Does |
/// | --- | --- | --- |
/// | [onSignUp] | writes nothing | writes the rows of the project for a new account |
/// | [admits] | admits everyone | answers whether a session may open |
/// | [trustNewDevices] | challenged | opens a session on a new device without a code |
/// | [requireVerifiedEmail] | a session at once | a sign-up by password proves its address before the account exists |
/// | [emails] | scribe's, in English | the templates of the codes and links |
/// | [notices] | scribe's, in English | the templates of the notices to the owner of an account |
/// | [muteNotice] | every notice sent | sends no notice of one kind |
/// | [rejectBreachedPasswords] | accepted | refuses a new password found in a leak |
/// | [requireMfa] | a second factor when the account has one | asks every session for a second factor |
/// | [totpIssuer] | the host of `PUBLIC_URL` | the name authenticator apps show |
/// | [phonePrefix] | no SMS | signs in by SMS the numbers that start with the prefix |
/// | [smsPerHour] | 300 | the SMS the role sends in an hour, all numbers together |
/// | [smsText] | scribe's, in English | the words of the SMS |
/// | [openId] | Google and Apple only | signs in through an OpenID Connect provider, one call per provider |
///
/// The generated code builds it with the name only; each setting is given
/// at most once, and refused once `AuthCapability.open` has read the role.
///
/// ```dart
/// @auth
/// AuthClient admin(AuthClientBuilder a) => a
///   ..admits((account) async => account.email!.endsWith('@example.com')
///       ? const Admitted()
///       : const NotAdmitted('not_staff'))
///   ..emails(signInCode: Smtp.adminSignInCode);
/// ```
final class AuthClientBuilder extends AuthClient {
  /// The settings of the role named [name], which the generated code
  /// passes.
  ///
  /// Throws an [ArgumentError] for a name that is not 2 to 32 lowercase
  /// letters, digits or dashes starting with a letter.
  AuthClientBuilder(super.name) : super._();

  /// Writes the rows of the project for each new account of this role with
  /// [write], given the account and the fields the sign-up carried.
  ///
  /// It runs as that account, inside the transaction that creates it: if it
  /// throws, the account is not created, and the sign-up throws it.
  ///
  /// ```dart
  /// a..onSignUp((account, fields) async {
  ///   await Database.profiles.insert(ProfileDraft(firstName: fields['first_name']! as String));
  /// });
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second function, and a
  /// [StateError] once the role is open.
  void onSignUp(
    Future<void> Function(Account account, Map<String, Object?> fields) write,
  ) {
    _seal.check('sign-up', _onSignUp);
    _onSignUp = write;
  }

  /// Asks [condition] before every session of this role opens, after the
  /// ban, and before an account of it is created.
  ///
  /// A [NotAdmitted] refuses with its reason, which the refusal carries as
  /// `SignInRefused.detail`. Without it, every account is admitted.
  ///
  /// Throws a [DuplicateDeclarationError] for a second condition, and a
  /// [StateError] once the role is open.
  void admits(Future<Admission> Function(Account account) condition) {
    _seal.check('admission', _admits);
    _admits = condition;
  }

  /// Opens a session on a device not trusted yet at once, instead of
  /// sending a code to the owner of the account first.
  ///
  /// A role whose people sign in from shared or short-lived devices, such
  /// as a kiosk, takes it; a stolen password then opens a session anywhere,
  /// which the challenge would have stopped.
  ///
  /// Throws a [DuplicateDeclarationError] when given twice, and a
  /// [StateError] once the role is open.
  void trustNewDevices() {
    _seal.check('device trust', _trustsNewDevices ? true : null);
    _trustsNewDevices = true;
  }

  /// Proves the address of each sign-up by password with a code before the
  /// account is created, instead of creating it and opening a session at
  /// once.
  ///
  /// `signUp.password` then answers `ChallengeRequired` whether the address
  /// is free or not, so a sign-up never says that an address is in use:
  /// for a free address the code is sent and the account is created once
  /// `signIn.confirm` spends it, with the password and the fields given at
  /// sign-up; for a taken one, the owner receives the notice
  /// [AuthNoticeKind.accountExists] and the challenge answered opens
  /// nothing. No account ever holds an address its owner did not prove, so
  /// no one can take an address before its owner arrives. It needs the
  /// mail: a sign-up of such a role throws a [StateError] when no email can
  /// be sent.
  ///
  /// Throws a [DuplicateDeclarationError] when given twice, and a
  /// [StateError] once the role is open.
  void requireVerifiedEmail() {
    _seal.check('email verification', _verifiesEmailFirst ? true : null);
    _verifiesEmailFirst = true;
  }

  /// Writes the emails of this role with the project's templates: the
  /// sign-in code with [signInCode], the reset link with [passwordReset],
  /// the proof of an email with [emailVerification], the code of a sign-up
  /// with [signUpCode], the code of a sign-in without password with
  /// [emailCode], the code that proves the owner of a session again with
  /// [reauthenticationCode], and the code that proves a new address with
  /// [emailChangeCode], each in place of scribe's when given.
  ///
  /// A template is a `@smtp` declaration of the project typed by
  /// [AuthMail], so the words, the language and the address of the links
  /// are the project's.
  ///
  /// ```dart
  /// a..emails(passwordReset: Smtp.passwordReset);
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] when given twice, and a
  /// [StateError] once the role is open.
  void emails({
    SmtpClient<AuthMail>? signInCode,
    SmtpClient<AuthMail>? passwordReset,
    SmtpClient<AuthMail>? emailVerification,
    SmtpClient<AuthMail>? signUpCode,
    SmtpClient<AuthMail>? emailCode,
    SmtpClient<AuthMail>? reauthenticationCode,
    SmtpClient<AuthMail>? emailChangeCode,
  }) {
    _seal.check('emails', _emails.isEmpty ? null : _emails);
    _emails.addAll({
      TokenPurpose.signIn: ?signInCode,
      TokenPurpose.passwordReset: ?passwordReset,
      TokenPurpose.emailVerification: ?emailVerification,
      TokenPurpose.signUp: ?signUpCode,
      TokenPurpose.emailSignIn: ?emailCode,
      TokenPurpose.reauthentication: ?reauthenticationCode,
      TokenPurpose.emailChange: ?emailChangeCode,
    });
  }

  /// Signs in by SMS the numbers that start with [prefix], such as `+33`
  /// for France or `+1415` for San Francisco; each call adds one.
  ///
  /// A role sends no SMS until it names where: an SMS costs money, and
  /// numbers of a few countries are rented by fraudsters who make servers
  /// text them in loops, for a share of what the operator bills. A number
  /// outside every prefix is refused as invalid input, before any SMS.
  ///
  /// ```dart
  /// a
  ///   ..phonePrefix('+33')
  ///   ..phonePrefix('+32');
  /// ```
  ///
  /// Throws an [ArgumentError] for a prefix that is not `+` and 1 to 14
  /// digits, a [DuplicateDeclarationError] for a prefix given twice, and a
  /// [StateError] once the role is open.
  void phonePrefix(String prefix) {
    if (!RegExp(r'^\+[1-9]\d{0,13}$').hasMatch(prefix)) {
      throw ArgumentError.value(prefix, 'prefix', 'must be + and digits');
    }
    _seal.check(
      'phone prefix $prefix',
      _phonePrefixes.contains(prefix) ? 1 : null,
    );
    _phonePrefixes.add(prefix);
  }

  /// Sends [limit] SMS an hour at most for this role, all numbers
  /// together, instead of 300.
  ///
  /// It is the last guard against the bill of a fraud that rotates both
  /// its numbers and its addresses past the limits of each: once spent, the
  /// SMS of the role are refused as too many attempts until the hour
  /// refills.
  ///
  /// Throws an [ArgumentError] unless [limit] is 1 to 100000, a
  /// [DuplicateDeclarationError] when given twice, and a [StateError] once
  /// the role is open.
  void smsPerHour(int limit) {
    if (limit < 1 || limit > 100000) {
      throw ArgumentError.value(limit, 'limit', 'must be 1 to 100000');
    }
    _seal.check('SMS per hour', _smsPerHour);
    _smsPerHour = limit;
  }

  /// Words the SMS of this role with [text], given each code as an
  /// [AuthSms].
  ///
  /// `auth` adds the line `@<host> #<code>` at the end when `PUBLIC_URL` is
  /// set, whatever [text] writes, so the phone offers the code only to that
  /// site. The whole message has 640 characters at most.
  ///
  /// ```dart
  /// a..smsText((sms) => 'Ton code ${sms.secret} expire dans ${sms.lifetime.inMinutes} minutes.');
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] when given twice, and a
  /// [StateError] once the role is open.
  void smsText(String Function(AuthSms sms) text) {
    _seal.check('SMS text', _smsText);
    _smsText = text;
  }

  /// Writes the notices of this role with the project's templates: the
  /// notice of a sign-up with an address already in use with
  /// [accountExists], of an email replaced, sent to the old address, with
  /// [emailChanged], of a phone replaced with [phoneChanged], of a session
  /// on a new device with [newDevice], and of a password replaced with
  /// [passwordChanged], each in place of scribe's when given.
  ///
  /// A template is a `@smtp` declaration of the project typed by
  /// [AuthNotice].
  ///
  /// ```dart
  /// a..notices(accountExists: Smtp.accountExists);
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] when given twice, and a
  /// [StateError] once the role is open.
  void notices({
    SmtpClient<AuthNotice>? accountExists,
    SmtpClient<AuthNotice>? emailChanged,
    SmtpClient<AuthNotice>? phoneChanged,
    SmtpClient<AuthNotice>? newDevice,
    SmtpClient<AuthNotice>? passwordChanged,
  }) {
    _seal.check('notices', _notices.isEmpty ? null : _notices);
    _notices.addAll({
      AuthNoticeKind.accountExists: ?accountExists,
      AuthNoticeKind.emailChanged: ?emailChanged,
      AuthNoticeKind.phoneChanged: ?phoneChanged,
      AuthNoticeKind.newDevice: ?newDevice,
      AuthNoticeKind.passwordChanged: ?passwordChanged,
    });
  }

  /// Refuses every new password of this role that appears in a leak of
  /// another service, at sign-up, reset, change or set.
  ///
  /// The check sends the first five characters of the SHA-1 of the
  /// password to Pwned Passwords, never the password, and looks for the
  /// rest in the answer; a service that does not answer in three seconds
  /// lets the password through. A refused password answers
  /// `breachedPassword`, so the client asks for another one.
  ///
  /// Throws a [DuplicateDeclarationError] when given twice, and a
  /// [StateError] once the role is open.
  void rejectBreachedPasswords() {
    _seal.check('leaked passwords', _rejectsBreached ? true : null);
    _rejectsBreached = true;
  }

  /// Asks every account of this role for a second factor before any
  /// session opens: an account without an authenticator app adds one at
  /// its next sign-in, or right after its sign-up.
  ///
  /// A role whose people hold the keys of the project, a back office or a
  /// console, takes it: a stolen password, or a phished one, then opens
  /// nothing without the phone that holds the app. The sign-in answers
  /// `MfaEnrollmentRequired` with the secret of a new app, and
  /// `signIn.secondFactor` opens the session once a first code confirms it,
  /// with the recovery codes of the app.
  ///
  /// Throws a [DuplicateDeclarationError] when given twice, and a
  /// [StateError] once the role is open.
  void requireMfa() {
    _seal.check('second factor', _requiresMfa ? true : null);
    _requiresMfa = true;
  }

  /// Names this role [issuer] in authenticator apps, instead of the host
  /// of `PUBLIC_URL`.
  ///
  /// ```dart
  /// a..totpIssuer('Fiber Admin');
  /// ```
  ///
  /// Throws an [ArgumentError] for a name empty or longer than 64
  /// characters, or with a colon, which the address of an app reserves; a
  /// [DuplicateDeclarationError] when given twice; and a [StateError] once
  /// the role is open.
  void totpIssuer(String issuer) {
    if (issuer.isEmpty || issuer.length > 64 || issuer.contains(':')) {
      throw ArgumentError.value(
        issuer,
        'issuer',
        'must be 1 to 64 characters, no colon',
      );
    }
    _seal.check('authenticator issuer', _totpIssuer);
    _totpIssuer = issuer;
  }

  /// Signs this role in through the OpenID Connect provider [name], such
  /// as Microsoft Entra ID, Keycloak, Auth0 or Okta; each call adds one.
  ///
  /// A role whose people already have an account at their organisation
  /// signs them in with it, and a back office lets in only the provider of
  /// its staff: a provider is accepted by the roles that name it, and by
  /// no other. The issuer and the client identifiers change from one
  /// deployment to the next, so they come from the environment,
  /// `OPENID_<NAME>_ISSUER` and `OPENID_<NAME>_CLIENT_IDS`, `<NAME>` being
  /// [name] in upper case with underscores for dashes; `AuthCapability.open`
  /// refuses to start without them. The keys are found through the
  /// discovery document of the issuer, and a token must carry the nonce of
  /// `signIn.nonce`, as for Google.
  ///
  /// ```dart
  /// @auth
  /// AuthClient staff(AuthClientBuilder a) => a..openId('keycloak');
  ///
  /// // OPENID_KEYCLOAK_ISSUER=https://sso.example.com/realms/staff
  /// // OPENID_KEYCLOAK_CLIENT_IDS=back-office
  /// await Auth.staff.signIn.openId('keycloak', idToken, nonce: nonce, device: device);
  /// ```
  ///
  /// Throws an [ArgumentError] for a name that is not 2 to 32 lowercase
  /// letters, digits or dashes starting with a letter, a
  /// [DuplicateDeclarationError] for a name given twice, and a
  /// [StateError] once the role is open.
  void openId(String name) {
    AuthClient._name.check(name);
    _seal.check('OpenID provider $name', _openIds.contains(name) ? 1 : null);
    _openIds.add(name);
  }

  /// Sends no notice of [kind] for this role.
  ///
  /// The notices tell the owner of an account what happened to it without
  /// them, which is how a stolen password or a stolen session gets noticed;
  /// a role mutes one only when its people hear of it another way, such as
  /// the notice of a new device for a role that signs in from shared
  /// devices all day.
  ///
  /// ```dart
  /// a..muteNotice(AuthNoticeKind.newDevice);
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a kind muted twice, and a
  /// [StateError] once the role is open.
  void muteNotice(AuthNoticeKind kind) {
    _seal.check('muted ${kind.name}', _muted.contains(kind) ? kind : null);
    _muted.add(kind);
  }
}
