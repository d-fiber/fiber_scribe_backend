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

import 'dart:io';
import 'dart:math';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/credential/mfa/totp.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/message/mail/auth_emails.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/message/mail/notice_emails.dart';
import 'package:fiber_scribe_backend/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_scribe_backend/src/http/rate_limit/drivers/valkey_rate_limiter.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../../support/clients.dart';

/// The settings of the tests, with an application address so that links
/// are sent, the Google clients [googleClientIds], the Apple clients
/// [appleClientIds], the key of Sign in with Apple [appleSigning] and the
/// OpenID Connect providers [openIdProviders] when given.
AuthSettings testSettings({
  Set<String> googleClientIds = const {},
  Set<String> appleClientIds = const {},
  AppleSigning? appleSigning,
  Map<String, OpenIdSettings> openIdProviders = const {},
}) => AuthSettings(
  sessionSecret: 'a-session-secret-of-at-least-32-characters',
  tokenSecret: 'a-token-secret-of-at-least-32-characters!!',
  appUrl: Uri.parse('https://app.example.com'),
  googleClientIds: googleClientIds,
  appleClientIds: appleClientIds,
  appleSigning: appleSigning,
  passkeyRpId: 'app.example.com',
  passkeyOrigins: const {'https://app.example.com'},
  openIdProviders: openIdProviders,
);

/// The outbox of the emails `auth` sent during a test, null outside one.
MailOutbox? _outbox;

/// The outbox of the SMS `auth` sent during a test, null outside one.
SmsOutbox? _sms;

/// The SMS `auth` sent since [openAuth], oldest first.
List<SmsMessage> sentSms() => _sms?.messages ?? const [];

/// The six digits of the last SMS sent to [phone].
String lastSmsCode(String phone) => RegExp(
  r'\d{6}',
).firstMatch(sentSms().lastWhere((sms) => sms.to == phone).text)![0]!;

/// A French mobile number no other test uses.
String freshPhone() => '+336${List.generate(8, (_) => _random.nextInt(10)).join()}';

/// The caller of each sign-up of a test role, in order.
final List<Caller?> signUpCallers = [];

/// A role named [name] whose sign-ups write nothing and record their
/// caller in [signUpCallers], answering [admission] when asked.
///
/// With [failSignUp], every sign-up throws inside its transaction, so the
/// account must not be created. With [verifiedEmail], a sign-up by password
/// proves its address before the account exists. [phonePrefixes] are the
/// numbers the role signs in by SMS, [smsPerHour] its hourly budget.
AuthClient testRole(
  String name, {
  bool failSignUp = false,
  bool verifiedEmail = false,
  Admission admission = const Admitted(),
  List<String> phonePrefixes = const ['+33'],
  int? smsPerHour,
}) {
  final role = AuthClientBuilder(name)
    ..onSignUp((account, fields) async {
      signUpCallers.add(RequestScope.current?.caller);
      signUpFields.add(fields);
      if (failSignUp) throw StateError('the project refused the sign-up');
    })
    ..admits((account) async => admission);
  if (verifiedEmail) role.requireVerifiedEmail();
  phonePrefixes.forEach(role.phonePrefix);
  if (smsPerHour != null) role.smsPerHour(smsPerHour);
  return role;
}

/// The fields of each sign-up of a test role, in order.
final List<Map<String, Object?>> signUpFields = [];

/// Opens Postgres, Valkey, the limiter, a fake mail and `auth` for [roles],
/// and applies the migrations.
///
/// Valkey is read from `VALKEY_TEST_URL`. The emails land in an outbox
/// that [sentMails] reads, and passwords are hashed with cheap parameters
/// so the suite stays fast.
Future<void> openAuth(List<AuthClient> roles, {AuthSettings? settings}) async {
  await TestDatabase.open();
  await Valkey.open(Platform.environment['VALKEY_TEST_URL'] ?? '');
  RateLimiter.open();
  _outbox = SmtpCapability.fake();
  _sms = SmsCapability.fake();
  AuthCapability.open(
    settings ?? testSettings(),
    roles: roles,
    hasher: PasswordHasher(memoryKib: 256, iterations: 1),
  );
  await DatabaseCapability.migrate();
}

/// Closes what [openAuth] opened.
Future<void> closeAuth() async {
  AuthCapability.reset();
  SmtpCapability.reset();
  SmsCapability.reset();
  _outbox = null;
  _sms = null;
  RateLimiter.port = null;
  RateLimiter.peekPort = null;
  RateLimiter.refundPort = null;
  await Valkey.close();
  await TestDatabase.close();
  Migrations.reset();
}

/// The emails `auth` sent with scribe's templates since [openAuth], each as
/// the [AuthMail] it was made of, grouped by template in the order of the
/// list below, and in the order they were sent within a template: a test
/// that wants the last email of a purpose looks it up by its purpose.
List<AuthMail> sentMails() => [
  for (final template in [
    signInCodeEmail,
    passwordResetEmail,
    emailVerificationEmail,
    signUpCodeEmail,
    emailCodeEmail,
    reauthenticationCodeEmail,
    emailChangeCodeEmail,
  ])
    for (final mail in _outbox?.sent(template) ?? const <SentMail<AuthMail>>[]) mail.data,
];

/// The emails of [purpose] sent since [openAuth], once at least [count] of
/// them are, waiting up to five seconds for a delivery that runs after its
/// answer, such as a reset link; fewer when the wait runs out.
///
/// ```dart
/// await asRequest(() => user.passwords.requestReset(email));
/// final link = (await mailsOf(TokenPurpose.passwordReset)).last.secret;
/// ```
Future<List<AuthMail>> mailsOf(TokenPurpose purpose, {int count = 1}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (true) {
    final mails = [
      for (final mail in sentMails())
        if (mail.purpose == purpose) mail,
    ];
    if (mails.length >= count || DateTime.now().isAfter(deadline)) {
      return mails;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// The secret of the last reset link sent, once it is.
Future<String> lastResetLink({int count = 1}) async =>
    (await mailsOf(TokenPurpose.passwordReset, count: count)).last.secret;

/// The notices `auth` sent with scribe's templates since [openAuth].
List<AuthNotice> sentNotices() => [
  for (final template in [
    accountExistsEmail,
    emailChangedEmail,
    phoneChangedEmail,
    newDeviceEmail,
    passwordChangedEmail,
    mfaEnabledEmail,
    mfaDisabledEmail,
    recoveryCodeUsedEmail,
    passkeyAddedEmail,
    passkeyRemovedEmail,
  ])
    for (final notice in _outbox?.sent(template) ?? const <SentMail<AuthNotice>>[]) notice.data,
];

/// Forgets the emails sent so far, so that [sentMails] starts empty.
void forgetSentMails() => _outbox = SmtpCapability.fake();

/// The source of the addresses [asRequest] draws, which need not be
/// secret.
final Random _random = Random();

/// Runs [body] as a request from an address no other test uses.
Future<T> asRequest<T>(Future<T> Function() body) => RequestScope.run(
  RequestScope(
    requestId: Identifier.next(),
    ip:
        '10.${_random.nextInt(256)}.${_random.nextInt(256)}.'
        '${_random.nextInt(256)}',
  ),
  body,
);

/// Makes every limit of `auth` count through a Valkey that cannot be
/// reached, until [closeAuth], as while Valkey is down.
///
/// The limits fail closed, so every call they count is refused as
/// [Limited.unavailable] with the penalty of its limit, which a test reads
/// in the `limiterUnavailable` of the refusal.
///
/// ```dart
/// useUnreachableLimiter();
/// final refused = await asRequest(() => user.signIn.password(...));
/// ```
void useUnreachableLimiter() {
  final unreachable = ValkeyClient(
    ValkeyUrl.parse('valkey://127.0.0.1:1?connect_timeout_ms=200'),
  );
  addTearDown(unreachable.close);
  final blind = ValkeyRateLimiter(unreachable);
  RateLimiter.port = blind.hit;
  RateLimiter.peekPort = blind.peek;
  RateLimiter.refundPort = blind.refund;
}

/// An email no other test uses.
String freshEmail() => 'person-${Identifier.next().substring(24)}@example.com';

/// A device no other test uses, with [token] when given.
DeviceProof freshDevice({String? token}) => DeviceProof('device-${Identifier.next().substring(24)}', token: token);

/// The nonce [role] issues to [device] for a sign-in through a provider,
/// asked from an address no other test uses.
Future<String> issuedNonce(AuthClient role, DeviceProof device) async =>
    (await asRequest(() => role.signIn.nonce(device: device)) as NonceIssued).nonce;

/// The code an authenticator app shows at [at] for [secret], the base32
/// secret of a `TotpStarted`.
///
/// ```dart
/// await user.mfa.confirmTotp(caller, totpCodeOf(started.secret, clock.now()));
/// ```
String totpCodeOf(String secret, DateTime at) => Totp.codeAt(_base32(secret), Totp.stepAt(at));

/// The bytes [text] holds in the base32 of RFC 4648, without padding.
List<int> _base32(String text) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  final bytes = <int>[];
  var buffer = 0;
  var bits = 0;
  for (final character in text.split('')) {
    buffer = (buffer << 5) | alphabet.indexOf(character);
    bits += 5;
    if (bits >= 8) {
      bytes.add((buffer >> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return bytes;
}
