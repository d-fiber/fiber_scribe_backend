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
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';

/// A code or a link that `auth` sends to the owner of an account, as the
/// email templates of `auth` receive it.
///
/// `auth` writes no words itself: each purpose has a template, an
/// `SmtpClient<AuthMail>`, that turns this value into an email. scribe gives
/// one per purpose in plain English, and a role takes the project's own
/// with `AuthClientBuilder.emails`, so a project rewords them, translates
/// them or points the links at its own pages.
///
/// A link carries its token in the fragment (`#token=`), which a browser
/// never sends to a server, so the token stays out of access logs and
/// `Referer` headers; the page reads it and calls the route that spends it.
///
/// ```dart
/// @smtp
/// SmtpClient<AuthMail> passwordReset(SmtpClientBuilder<AuthMail> m) => m
///   ..subject((mail) => 'Choisis un nouveau mot de passe')
///   ..text((mail) => 'Ouvre ce lien : ${mail.link}');
/// ```
@immutable
final class AuthMail {
  /// A message for [purpose], to [email], carrying [secret], about
  /// [accountId] once the account exists, and [link] when the purpose is a
  /// link and the application has an address.
  const AuthMail({
    required this.purpose,
    required this.role,
    required this.email,
    required this.secret,
    this.accountId,
    this.link,
  });

  /// What the message is for.
  final TokenPurpose purpose;

  /// The identifier of the account it is about, or null for the code of a
  /// sign-up, whose account is created once the code is confirmed.
  final String? accountId;

  /// The name of the role of the account.
  final String role;

  /// The email address it goes to, trimmed and in lower case.
  final String email;

  /// The six digits of a code, or the token a link carries, which a
  /// template that builds its own link puts in it.
  final String secret;

  /// The page of the application that spends [secret], under `PUBLIC_URL`:
  /// `/reset-password#token=...` for a reset, `/verify-email#token=...`
  /// for a proof of email; null for a code.
  final Uri? link;

  /// How long [secret] can be spent, which an email tells its reader.
  Duration get lifetime => purpose.lifetime;
}
