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

/// The email templates scribe gives `auth` for the codes and the links it
/// sends, one per purpose, in plain English, which a role replaces with
/// `AuthClientBuilder.emails`.
library;

import 'dart:convert';

import 'package:scribe/src/capabilities/messages/smtp/smtp_client.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/auth_mail.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';

/// The email of a sign-in code, which confirms a sign-in from a device not
/// trusted yet, named `auth-sign-in-code`.
///
/// ```dart
/// signInCodeEmail.name; // auth-sign-in-code
/// ```
final SmtpClient<AuthMail> signInCodeEmail =
    SmtpClientBuilder<AuthMail>('auth-sign-in-code')
      ..subject((mail) => 'Your sign-in code')
      ..text(
        (mail) =>
            'Your sign-in code is ${mail.secret}. It expires in '
            '${mail.lifetime.inMinutes} minutes.\n\n'
            'If you did not try to sign in, someone knows your password: '
            'change it.',
      )
      ..html(
        (mail) =>
            '<p>Your sign-in code is '
            '<strong>${htmlEscape.convert(mail.secret)}</strong>. It expires '
            'in ${mail.lifetime.inMinutes} minutes.</p>\n'
            '<p>If you did not try to sign in, someone knows your password: '
            'change it.</p>',
      );

/// The email of a password reset, which carries the link that sets a new
/// password, named `auth-password-reset`.
final SmtpClient<AuthMail> passwordResetEmail =
    SmtpClientBuilder<AuthMail>('auth-password-reset')
      ..subject((mail) => 'Reset your password')
      ..text(
        (mail) =>
            'Open this link to choose a new password. It expires in '
            '${mail.lifetime.inMinutes} minutes.\n\n${mail.link}\n\n'
            'If you did not ask for it, ignore this email.',
      )
      ..html(
        (mail) =>
            '<p><a href="${htmlEscape.convert('${mail.link}')}">Choose a new '
            'password</a>. The link expires in ${mail.lifetime.inMinutes} '
            'minutes.</p>\n'
            '<p>If you did not ask for it, ignore this email.</p>',
      );

/// The email that proves an address, which carries the link that proves
/// it, named `auth-email-verification`.
final SmtpClient<AuthMail> emailVerificationEmail =
    SmtpClientBuilder<AuthMail>('auth-email-verification')
      ..subject((mail) => 'Confirm your email')
      ..text((mail) => 'Open this link to confirm your email.\n\n${mail.link}')
      ..html(
        (mail) =>
            '<p><a href="${htmlEscape.convert('${mail.link}')}">Confirm your '
            'email</a>.</p>',
      );

/// The email of the code that proves the address of a sign-up before its
/// account is created, named `auth-sign-up-code`.
final SmtpClient<AuthMail> signUpCodeEmail =
    SmtpClientBuilder<AuthMail>('auth-sign-up-code')
      ..subject((mail) => 'Confirm your email')
      ..text(
        (mail) =>
            'Your confirmation code is ${mail.secret}. It expires in '
            '${mail.lifetime.inMinutes} minutes.\n\n'
            'If you did not create an account, ignore this email.',
      )
      ..html(
        (mail) =>
            '<p>Your confirmation code is '
            '<strong>${htmlEscape.convert(mail.secret)}</strong>. It expires '
            'in ${mail.lifetime.inMinutes} minutes.</p>\n'
            '<p>If you did not create an account, ignore this email.</p>',
      );

/// The email of the code that signs in to an account without a password,
/// named `auth-email-code`.
final SmtpClient<AuthMail> emailCodeEmail =
    SmtpClientBuilder<AuthMail>('auth-email-code')
      ..subject((mail) => 'Your sign-in code')
      ..text(
        (mail) =>
            'Your sign-in code is ${mail.secret}. It expires in '
            '${mail.lifetime.inMinutes} minutes.\n\n'
            'If you did not ask for it, ignore this email: no one can sign '
            'in without the code.',
      )
      ..html(
        (mail) =>
            '<p>Your sign-in code is '
            '<strong>${htmlEscape.convert(mail.secret)}</strong>. It expires '
            'in ${mail.lifetime.inMinutes} minutes.</p>\n'
            '<p>If you did not ask for it, ignore this email: no one can sign '
            'in without the code.</p>',
      );

/// The email of the code that proves the owner of a session again before
/// a sensitive change, named `auth-reauthentication-code`.
final SmtpClient<AuthMail> reauthenticationCodeEmail =
    SmtpClientBuilder<AuthMail>('auth-reauthentication-code')
      ..subject((mail) => 'Confirm it is you')
      ..text(
        (mail) =>
            'Your confirmation code is ${mail.secret}. It expires in '
            '${mail.lifetime.inMinutes} minutes.\n\n'
            'It was asked to change the security of your account. If it '
            'was not you, change your password.',
      )
      ..html(
        (mail) =>
            '<p>Your confirmation code is '
            '<strong>${htmlEscape.convert(mail.secret)}</strong>. It expires '
            'in ${mail.lifetime.inMinutes} minutes.</p>\n'
            '<p>It was asked to change the security of your account. If it '
            'was not you, change your password.</p>',
      );

/// The email of the code that proves a new address before it replaces the
/// old one, named `auth-email-change-code`.
final SmtpClient<AuthMail> emailChangeCodeEmail =
    SmtpClientBuilder<AuthMail>('auth-email-change-code')
      ..subject((mail) => 'Confirm your new email')
      ..text(
        (mail) =>
            'Your confirmation code is ${mail.secret}. It expires in '
            '${mail.lifetime.inMinutes} minutes.\n\n'
            'If you did not ask to use this address, ignore this email.',
      )
      ..html(
        (mail) =>
            '<p>Your confirmation code is '
            '<strong>${htmlEscape.convert(mail.secret)}</strong>. It expires '
            'in ${mail.lifetime.inMinutes} minutes.</p>\n'
            '<p>If you did not ask to use this address, ignore this email.</p>',
      );

/// scribe's template of the email of [purpose], which a role uses unless
/// `AuthClientBuilder.emails` gave its own.
///
/// Throws a [StateError] for a purpose no email carries: a code by SMS, a
/// ticket, a challenge or a nonce.
///
/// ```dart
/// scribeEmailOf(TokenPurpose.passwordReset).name; // auth-password-reset
/// ```
SmtpClient<AuthMail> scribeEmailOf(TokenPurpose purpose) => switch (purpose) {
  TokenPurpose.signIn => signInCodeEmail,
  TokenPurpose.passwordReset => passwordResetEmail,
  TokenPurpose.emailVerification => emailVerificationEmail,
  TokenPurpose.signUp => signUpCodeEmail,
  TokenPurpose.emailSignIn => emailCodeEmail,
  TokenPurpose.reauthentication => reauthenticationCodeEmail,
  TokenPurpose.emailChange => emailChangeCodeEmail,
  TokenPurpose.phoneSignIn ||
  TokenPurpose.phoneSignUp ||
  TokenPurpose.phoneChange ||
  TokenPurpose.secondFactor ||
  TokenPurpose.mfaEnrollment ||
  TokenPurpose.passkeyRegistration ||
  TokenPurpose.passkeySignIn ||
  TokenPurpose.providerNonce => throw StateError(
    'The purpose ${purpose.name} is sent by no email.',
  ),
};
