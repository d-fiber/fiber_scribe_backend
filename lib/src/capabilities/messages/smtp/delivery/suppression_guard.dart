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

import 'package:scribe/src/capabilities/messages/smtp/address/mail_address.dart';
import 'package:scribe/src/capabilities/messages/smtp/delivery/delivery_outcome.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/suppression/suppression_list.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of mail, whose lines carry the scope `mail`.
const Logger _log = Logger('mail');

/// The guard of the suppression list: it holds back the addresses a server
/// refused for good, and adds those it refuses.
///
/// Mailing an address a server called unknown spends the quota and the
/// reputation of the sender for nothing; the list remembers the refusal.
///
/// It is both a guard, [admit], that removes the suppressed recipients before
/// the service, and an observer, [heard], that suppresses the recipients a
/// refusal names. A list that cannot answer holds nothing back.
///
/// `SmtpCapability.open` gives it the list in Postgres.
///
/// ```dart
/// final suppression = SuppressionGuard(const PostgresSuppressionList());
/// Delivery(mailer, from: sender, guards: [suppression.admit], observers: [suppression.heard]);
/// ```
final class SuppressionGuard {
  /// The guard of [list].
  const SuppressionGuard(this.list);

  /// The list read and filled.
  final SuppressionList list;

  /// [email] without the recipients on [list], or null when none is left;
  /// those held back are logged by their count.
  ///
  /// A list that cannot answer holds nothing back: an email sent to a dead
  /// address is better than an email lost.
  Future<Email?> admit(Email email) async {
    final Set<MailAddress> suppressed;
    try {
      suppressed = await list.suppressedAmong(email.recipients);
    } on Exception catch (error) {
      _log.warning(
        'suppression list not read, the email is sent',
        fields: {'id': email.id, 'reason': '$error'},
      );
      return email;
    }
    if (suppressed.isEmpty) return email;
    final kept = {
      for (final address in email.recipients)
        if (!suppressed.contains(address)) address,
    };
    _log.info(
      'recipients held back, on the suppression list',
      fields: {'id': email.id, 'held': suppressed.length, 'kept': kept.length},
    );
    return kept.isEmpty ? null : email.onlyFor(kept);
  }

  /// Puts on [list] the recipients a refusal of [outcome] names, and logs
  /// rather than throws when it cannot.
  Future<void> heard(DeliveryOutcome outcome) async {
    if (outcome is! DeliveryRefused) return;
    for (final address in outcome.refusal.recipients) {
      try {
        await list.suppress(address, outcome.refusal.message);
      } on Exception catch (error) {
        _log.warning(
          'recipient not put on the suppression list',
          fields: {'reason': '$error'},
        );
      }
    }
  }
}
