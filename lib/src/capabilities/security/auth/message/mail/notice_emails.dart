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

/// The email templates scribe gives `auth` for the notices to the owner of
/// an account, one per kind, in plain English, which a role replaces with
/// `AuthClientBuilder.notices`.
library;

import 'dart:convert';

import 'package:scribe/src/capabilities/messages/smtp/smtp_client.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/auth_notice.dart';

/// The notice to the owner of an address that someone tried to create an
/// account with, named `auth-account-exists`.
final SmtpClient<AuthNotice> accountExistsEmail =
    SmtpClientBuilder<AuthNotice>('auth-account-exists')
      ..subject((notice) => 'You already have an account')
      ..text(
        (notice) =>
            'Someone tried to create an account with this address, which '
            'already has one.\n\n'
            'If it was you, sign in, or reset your password if you forgot '
            'it. If it was not, ignore this email: nothing changed.',
      )
      ..html(
        (notice) =>
            '<p>Someone tried to create an account with this address, which '
            'already has one.</p>\n'
            '<p>If it was you, sign in, or reset your password if you forgot '
            'it. If it was not, ignore this email: nothing changed.</p>',
      );

/// The notice to the old address of an account whose email was replaced,
/// named `auth-email-changed`.
final SmtpClient<AuthNotice> emailChangedEmail =
    SmtpClientBuilder<AuthNotice>('auth-email-changed')
      ..subject((notice) => 'Your email was changed')
      ..text(
        (notice) =>
            'The email of your account was replaced by another address.\n\n'
            'If you did not do it, contact us at once: someone else may hold '
            'your account.',
      )
      ..html(
        (notice) =>
            '<p>The email of your account was replaced by another '
            'address.</p>\n'
            '<p>If you did not do it, contact us at once: someone else may '
            'hold your account.</p>',
      );

/// The notice to the owner of an account whose phone was replaced, named
/// `auth-phone-changed`.
final SmtpClient<AuthNotice> phoneChangedEmail =
    SmtpClientBuilder<AuthNotice>('auth-phone-changed')
      ..subject((notice) => 'Your phone number was changed')
      ..text(
        (notice) =>
            'The phone number of your account was replaced.\n\n'
            'If you did not do it, change your password and contact us.',
      )
      ..html(
        (notice) =>
            '<p>The phone number of your account was replaced.</p>\n'
            '<p>If you did not do it, change your password and contact '
            'us.</p>',
      );

/// Where a notice came from, as a sentence of its email, or nothing when
/// neither the address nor the user agent of the request is known.
String _origin(AuthNotice notice) {
  final where = [
    if (notice.userAgent case final agent?) agent,
    if (notice.ip case final ip?) 'from $ip',
  ].join(', ');
  return where.isEmpty ? '' : ' ($where)';
}

/// The notice of a session opened on a device the account did not trust,
/// named `auth-new-device`.
final SmtpClient<AuthNotice> newDeviceEmail =
    SmtpClientBuilder<AuthNotice>('auth-new-device')
      ..subject((notice) => 'New sign-in to your account')
      ..text(
        (notice) =>
            'Your account was just signed in to from a new device'
            '${_origin(notice)}.\n\n'
            'If it was you, there is nothing to do. If it was not, change '
            'your password and sign out of your other sessions.',
      )
      ..html(
        (notice) =>
            '<p>Your account was just signed in to from a new device'
            '${htmlEscape.convert(_origin(notice))}.</p>\n'
            '<p>If it was you, there is nothing to do. If it was not, change '
            'your password and sign out of your other sessions.</p>',
      );

/// The notice of a password replaced, named `auth-password-changed`.
final SmtpClient<AuthNotice> passwordChangedEmail =
    SmtpClientBuilder<AuthNotice>('auth-password-changed')
      ..subject((notice) => 'Your password was changed')
      ..text(
        (notice) =>
            'The password of your account was changed${_origin(notice)}.\n\n'
            'If you did not do it, reset your password at once and contact '
            'us.',
      )
      ..html(
        (notice) =>
            '<p>The password of your account was changed'
            '${htmlEscape.convert(_origin(notice))}.</p>\n'
            '<p>If you did not do it, reset your password at once and contact '
            'us.</p>',
      );

/// The notice of an authenticator app added to the account, named
/// `auth-mfa-enabled`.
final SmtpClient<AuthNotice> mfaEnabledEmail =
    SmtpClientBuilder<AuthNotice>('auth-mfa-enabled')
      ..subject((notice) => 'Two-step sign-in is on')
      ..text(
        (notice) =>
            'An authenticator app now protects your account'
            '${_origin(notice)}.\n\n'
            'Keep your recovery codes somewhere safe. If you did not do it, '
            'reset your password and contact us.',
      )
      ..html(
        (notice) =>
            '<p>An authenticator app now protects your account'
            '${htmlEscape.convert(_origin(notice))}.</p>\n'
            '<p>Keep your recovery codes somewhere safe. If you did not do '
            'it, reset your password and contact us.</p>',
      );

/// The notice of an authenticator app removed from the account, named
/// `auth-mfa-disabled`.
final SmtpClient<AuthNotice> mfaDisabledEmail =
    SmtpClientBuilder<AuthNotice>('auth-mfa-disabled')
      ..subject((notice) => 'Two-step sign-in is off')
      ..text(
        (notice) =>
            'The authenticator app of your account was removed'
            '${_origin(notice)}.\n\n'
            'If you did not do it, reset your password at once and contact '
            'us.',
      )
      ..html(
        (notice) =>
            '<p>The authenticator app of your account was removed'
            '${htmlEscape.convert(_origin(notice))}.</p>\n'
            '<p>If you did not do it, reset your password at once and '
            'contact us.</p>',
      );

/// The notice of a recovery code spent to sign in, named
/// `auth-recovery-code-used`.
final SmtpClient<AuthNotice> recoveryCodeUsedEmail =
    SmtpClientBuilder<AuthNotice>('auth-recovery-code-used')
      ..subject((notice) => 'A recovery code was used')
      ..text(
        (notice) =>
            'A recovery code was just used to sign in to your account'
            '${_origin(notice)}.\n\n'
            'If it was not you, someone holds your codes: reset your '
            'password and make new codes.',
      )
      ..html(
        (notice) =>
            '<p>A recovery code was just used to sign in to your account'
            '${htmlEscape.convert(_origin(notice))}.</p>\n'
            '<p>If it was not you, someone holds your codes: reset your '
            'password and make new codes.</p>',
      );

/// The notice of a passkey added to the account, named
/// `auth-passkey-added`.
final SmtpClient<AuthNotice> passkeyAddedEmail =
    SmtpClientBuilder<AuthNotice>('auth-passkey-added')
      ..subject((notice) => 'A passkey was added to your account')
      ..text(
        (notice) =>
            'A passkey was added to your account${_origin(notice)}.\n\n'
            'If you did not do it, remove it from your account and change '
            'your password.',
      )
      ..html(
        (notice) =>
            '<p>A passkey was added to your account'
            '${htmlEscape.convert(_origin(notice))}.</p>\n'
            '<p>If you did not do it, remove it from your account and change '
            'your password.</p>',
      );

/// The notice of a passkey removed from the account, named
/// `auth-passkey-removed`.
final SmtpClient<AuthNotice> passkeyRemovedEmail =
    SmtpClientBuilder<AuthNotice>('auth-passkey-removed')
      ..subject((notice) => 'A passkey was removed from your account')
      ..text(
        (notice) =>
            'A passkey was removed from your account${_origin(notice)}.\n\n'
            'If you did not do it, change your password and contact us.',
      )
      ..html(
        (notice) =>
            '<p>A passkey was removed from your account'
            '${htmlEscape.convert(_origin(notice))}.</p>\n'
            '<p>If you did not do it, change your password and contact us.</p>',
      );

/// scribe's template of the notice of [kind], which a role uses unless
/// `AuthClientBuilder.notices` gave its own.
///
/// ```dart
/// scribeNoticeOf(AuthNoticeKind.newDevice).name; // auth-new-device
/// ```
SmtpClient<AuthNotice> scribeNoticeOf(AuthNoticeKind kind) => switch (kind) {
  AuthNoticeKind.accountExists => accountExistsEmail,
  AuthNoticeKind.emailChanged => emailChangedEmail,
  AuthNoticeKind.phoneChanged => phoneChangedEmail,
  AuthNoticeKind.newDevice => newDeviceEmail,
  AuthNoticeKind.passwordChanged => passwordChangedEmail,
  AuthNoticeKind.mfaEnabled => mfaEnabledEmail,
  AuthNoticeKind.mfaDisabled => mfaDisabledEmail,
  AuthNoticeKind.recoveryCodeUsed => recoveryCodeUsedEmail,
  AuthNoticeKind.passkeyAdded => passkeyAddedEmail,
  AuthNoticeKind.passkeyRemoved => passkeyRemovedEmail,
};
