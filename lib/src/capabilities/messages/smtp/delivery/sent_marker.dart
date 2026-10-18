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

import 'package:scribe/src/capabilities/messages/smtp/delivery/delivery_outcome.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/storage/cache/cache_store.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of mail, whose lines carry the scope `mail`.
const Logger _log = Logger('mail');

/// The marker `mail:sent:<id>` in Valkey that stops a retry of the queue from
/// sending again an email the service already took.
///
/// The queue delivers at least once, and SMTP takes no idempotency key: an instance that dies after the service took an email,
/// before the queue heard of it, would see the email sent twice. The marker
/// remembers, for a day, that the email went.
///
/// It is both a guard, [admit], that holds back an email whose marker exists,
/// and an observer, [heard], that writes the marker once the service took one.
/// A window stays: an instance that dies between the send and the marker lets a
/// retry send again. A store that fails sends rather than loses.
///
/// `SmtpCapability.open` gives it to the delivery, first among the guards and the
/// observers.
///
/// ```dart
/// const marker = SentMarker();
/// Delivery(mailer, from: sender, guards: [marker.admit], observers: [marker.heard]);
/// ```
final class SentMarker {
  /// The marker, in the cache store.
  const SentMarker();

  /// How long a marker is kept: a day, far longer than a queue takes to
  /// deliver a message again after an instance died.
  static const Duration lifetime = Duration(days: 1);

  /// [email], or null when its marker says it was already sent.
  ///
  /// A store that cannot answer lets it through: an email sent twice is
  /// better than an email lost.
  Future<Email?> admit(Email email) async {
    try {
      if (await CacheStore.current.get(_key(email)) == null) return email;
    } on Exception catch (error) {
      _log.warning(
        'sent marker not read, the email is sent',
        fields: {'id': email.id, 'reason': '$error'},
      );
      return email;
    }
    _log.info('email already sent, not sent again', fields: {'id': email.id});
    return null;
  }

  /// Marks the email of [outcome] when the service took it.
  ///
  /// A store that fails is logged and does not throw: throwing would make
  /// the queue try again, and send the email a second time.
  Future<void> heard(DeliveryOutcome outcome) async {
    if (outcome is! DeliverySent) return;
    try {
      await CacheStore.current.set(_key(outcome.email), '1', lifetime);
    } on Exception catch (error) {
      _log.warning(
        'sent marker not written, a retry may send the email again',
        fields: {'id': outcome.email.id, 'reason': '$error'},
      );
    }
  }

  /// The key of the marker of [email].
  static String _key(Email email) => 'mail:sent:${email.id}';
}
