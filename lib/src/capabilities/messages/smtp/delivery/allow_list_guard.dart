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

import 'package:scribe/src/capabilities/messages/smtp/address/allowed_domains.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of mail, whose lines carry the scope `mail`.
const Logger _log = Logger('mail');

/// The guard of a staging server: it holds back every recipient outside the
/// domains of `MAIL_ALLOW`.
///
/// A staging server often runs on a copy of the production data, with real
/// addresses in it; this guard keeps it from mailing them.
///
/// It keeps the recipients [AllowedDomains] lets through, logs how many
/// it held back, never their address, and holds the whole email back when none
/// is left.
///
/// `SmtpCapability.open(allow:)` adds it when `MAIL_ALLOW` is set.
///
/// ```dart
/// final guard = AllowListGuard(AllowedDomains.parse('example.com'));
/// await guard.admit(email); // only the example.com recipients, or null
/// ```
final class AllowListGuard {
  /// The guard of [domains].
  const AllowListGuard(this.domains);

  /// The domains let through.
  final AllowedDomains domains;

  /// [email] with only the recipients [domains] lets through, or null when
  /// none is left; those held back are logged by their count, never their
  /// address.
  Future<Email?> admit(Email email) async {
    final kept = email.recipients.where(domains.allows).toSet();
    final held = email.recipients.length - kept.length;
    if (held == 0) return email;
    _log.info(
      'recipients held back, outside MAIL_ALLOW',
      fields: {'id': email.id, 'held': held, 'kept': kept.length},
    );
    return kept.isEmpty ? null : email.onlyFor(kept);
  }
}
