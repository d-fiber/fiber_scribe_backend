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

import 'package:engine/kit.dart';
import 'package:scribe/src/process/config/kit_address.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

export 'package:engine/kit.dart' show SmtpSecurity;

/// The user an SMTP server authenticates the sender as, and the password,
/// null when the address carries none.
typedef SmtpCredentials = ({String user, String? password});

/// The address of the SMTP server, read from `MAIL_URL`: a relay of the
/// project's mail provider, or a local one.
///
/// ```text
/// smtp://user:password@smtp.example.com:587      STARTTLS, required
/// smtps://user:password@smtp.example.com:465     TLS from the first byte
/// smtp://127.0.0.1:1025?tls=none                 plain, for a local server only
/// ```
///
/// SMTP is the one transport: every provider takes it, and Amazon SES on
/// AWS answers at `email-smtp.<region>.amazonaws.com`, so a project moves
/// from one target to another by changing this address. A password holding
/// `/`, `@` or `:` is percent-encoded. `SmtpCapability.open` parses it.
///
/// ```dart
/// final url = MailUrl.parse('smtp://user:password@smtp.example.com');
/// url.port; // 587
/// ```
extension type MailUrl._(MailAddress _address) implements MailAddress {
  /// The address in [raw].
  ///
  /// The kit reads it, so that a server in any language accepts and
  /// refuses the same addresses: `tls=none` only after `smtp://` and only
  /// for a server on this machine or a name without a dot.
  ///
  /// Throws a [ConfigurationError] naming `MAIL_URL` when it is not usable.
  /// The message never quotes the address, which holds a password.
  factory MailUrl.parse(String raw) =>
      MailUrl._(configuredAddress(() => readMailAddress(raw)));

  /// The user and password to authenticate with, or null to send without
  /// authenticating, when the address names no user.
  ///
  /// A password without a user, as in `smtp://:secret@host`, is ignored,
  /// since `AUTH PLAIN` needs a user.
  SmtpCredentials? get credentials => switch (_address.user) {
    final user? => (user: user, password: _address.password),
    null => null,
  };

  /// The user to authenticate as, or null to send without authenticating.
  String? get username => _address.user;
}
