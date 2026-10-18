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

/// A code that `auth` sends by SMS, as the text of a role receives it.
///
/// A role words its SMS with `AuthClientBuilder.smsText`, a function of
/// this value; scribe's words are [defaultText]. Whatever the words, `auth`
/// adds the line `@<host> #<code>` at the end when `PUBLIC_URL` is set: a
/// phone that reads it offers the code only to that site, so a page that
/// imitates the site cannot get it filled in by the phone.
///
/// ```dart
/// a..smsText((sms) => 'Ton code : ${sms.secret}');
/// ```
@immutable
final class AuthSms {
  /// A code for [purpose], in [role], to [phone], of value [secret], about
  /// [accountId] once the account exists.
  const AuthSms({
    required this.purpose,
    required this.role,
    required this.phone,
    required this.secret,
    this.accountId,
  });

  /// What the code is for, `phoneSignIn` or `phoneSignUp`.
  final TokenPurpose purpose;

  /// The name of the role.
  final String role;

  /// The number it goes to, in the form E.164.
  final String phone;

  /// The six digits of the code.
  final String secret;

  /// The identifier of the account it opens, or null for a sign-up, whose
  /// account is created once the code is confirmed.
  final String? accountId;

  /// How long the code can be spent, which a text tells its reader.
  Duration get lifetime => purpose.lifetime;

  /// The words of scribe, in plain English.
  ///
  /// ```dart
  /// AuthSms.defaultText(sms); // Your code is 123456. It expires in 10 minutes.
  /// ```
  static String defaultText(AuthSms sms) =>
      'Your code is ${sms.secret}. It expires in '
      '${sms.lifetime.inMinutes} minutes.';
}
