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

/// What happened that the owner of an account must hear about, by email,
/// even though they did not ask for anything.
///
/// Each kind has its own template, so a project rewords one without the
/// others.
enum AuthNoticeKind {
  /// Someone tried to create an account with an address that already has
  /// one, in a role that proves the address before it creates anything:
  /// the person who tried learns nothing, and the owner is told, so they
  /// sign in or reset their password if it was them.
  accountExists,

  /// The email of the account was replaced; the notice goes to the old
  /// address, whose owner learns of a change they may not have made.
  emailChanged,

  /// The phone of the account was replaced.
  phoneChanged,

  /// A session opened on a device the account did not trust, with no code
  /// to prove it: a sign-in through Google or Apple, or with a password in
  /// a role that trusts new devices. The owner learns where from, and
  /// changes the password if it was not them.
  newDevice,

  /// The password of the account was replaced, by a reset link, by a
  /// change, or set on a recent session.
  passwordChanged,

  /// An authenticator app now protects the account.
  mfaEnabled,

  /// The authenticator app of the account was removed.
  mfaDisabled,

  /// A recovery code opened a session in place of the authenticator app:
  /// the owner may have lost the app, or someone holds the codes.
  recoveryCodeUsed,

  /// A passkey was added to the account.
  passkeyAdded,

  /// A passkey was removed from the account.
  passkeyRemoved,
}

/// A notice `auth` sends to the owner of an account, as its templates
/// receive it: what happened, to whom, from where, never a secret.
///
/// A sign-up that must not say whether an address is in use answers the
/// same in both cases, and the owner of a taken address learns of the
/// attempt from this notice instead. A role rewords the notices with
/// `AuthClientBuilder.notices`, with `@smtp` declarations typed by this
/// class.
///
/// ```dart
/// @smtp
/// SmtpClient<AuthNotice> accountExists(SmtpClientBuilder<AuthNotice> m) => m
///   ..subject((notice) => 'Tu as déjà un compte')
///   ..text((notice) => 'Connecte-toi, ou choisis un nouveau mot de passe.');
/// ```
@immutable
final class AuthNotice {
  /// A notice of [kind] to [email], about [accountId] of [role], for the
  /// request from [ip] by [userAgent] when they are known.
  const AuthNotice({
    required this.kind,
    required this.accountId,
    required this.role,
    required this.email,
    this.ip,
    this.userAgent,
  });

  /// What happened.
  final AuthNoticeKind kind;

  /// The identifier of the account it is about.
  final String accountId;

  /// The name of the role of the account.
  final String role;

  /// The email address it goes to, trimmed and in lower case.
  final String email;

  /// The address of the request that caused it, or null outside a request
  /// or behind a proxy that is not trusted.
  final String? ip;

  /// The `User-Agent` of the request that caused it, cut to 256
  /// characters, or null; what the client wrote, never a proof.
  final String? userAgent;
}
