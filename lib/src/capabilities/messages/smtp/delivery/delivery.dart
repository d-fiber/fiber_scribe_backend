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
import 'package:scribe/src/capabilities/messages/smtp/message/mail_attachment.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mailer.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of mail, whose lines carry the scope `mail`.
const Logger _log = Logger('mail');

/// A check an email passes before it reaches the service: it answers the email
/// with the recipients it lets through, or null to hold it back.
///
/// It is a function type because a guard has one thing to say, and the
/// analyser asks for a function where an interface would have one method.
/// Each guard is a method of the class that holds its state, passed by
/// tear-off. A guard logs what it holds back, by count, never by address.
///
/// ```dart
/// final DeliveryGuard guard = AllowListGuard(AllowedDomains(['example.com'])).admit;
/// await guard(email); // the email, fewer recipients, or null
/// ```
typedef DeliveryGuard = Future<Email?> Function(Email email);

/// What hears how a try to send an email ended, and never throws.
///
/// An observer reads the `DeliveryOutcome` and acts on its own subject: the
/// sent marker, the log, the suppression list, the callbacks. A new reader of the
/// outcomes, such as a metrics exporter, is one more observer.
///
/// ```dart
/// final DeliveryObserver count = (outcome) async => metrics.count('mail.${outcome.runtimeType}');
/// ```
typedef DeliveryObserver = Future<void> Function(DeliveryOutcome outcome);

/// The way of an email from the queue to the service: its guards, its files,
/// the mailer, and what is told of the outcome.
///
/// Sending an email is several decisions, each with its own subject: was
/// it already sent, may it go to these recipients, are they suppressed, are its
/// files still there, did the service take it, and who hears of it. Kept as a
/// chain of guards and observers, each decision lives in its own class, and a
/// new one is added without touching the others.
///
/// An email goes through five steps, in this order:
///
/// 1. the guards run one after the other, each on what the previous one let
///    through, and any of them can hold the email back;
/// 2. the email takes the default sender when it names none;
/// 3. the bytes of its stored attachments are read from the storage; one
///    gone holds the email back, logged;
/// 4. the mailer sends it, its attachments with it;
/// 5. the observers hear the outcome, `DeliverySent`, `DeliveryRefused` or
///    `DeliveryFailed`, in their order; a `DeliveryFailed` is then thrown
///    again for the queue to retry. A refusal of some recipients only is
///    told for them, and the email goes again to the others, from step 4.
///
/// `SmtpCapability.open` assembles it; a test builds one with its own guards:
///
/// ```dart
/// final delivery = Delivery(
///   mailer,
///   from: MailAddress('no-reply@fiber.dev'),
///   guards: [const SentMarker().admit],
///   observers: [const SentMarker().heard, const DeliveryLog().heard],
/// );
/// await delivery.deliver(email);
/// ```
final class Delivery {
  /// A delivery through [mailer], sending as [from] the emails that name no
  /// sender.
  Delivery(
    this._mailer, {
    required MailAddress from,
    List<DeliveryGuard> guards = const [],
    List<DeliveryObserver> observers = const [],
  }) : _from = from,
       _guards = guards,
       _observers = observers;

  /// The service the emails go through.
  final Mailer _mailer;

  /// The sender of the emails that name none.
  final MailAddress _from;

  /// The guards, in the order they run.
  final List<DeliveryGuard> _guards;

  /// The observers, in the order they hear.
  final List<DeliveryObserver> _observers;

  /// The service the emails go through.
  Mailer get mailer => _mailer;

  /// Sends [email] unless a guard holds it back.
  ///
  /// Throws a [MailUnavailable] when the service cannot take it now, for the
  /// queue to try again; a refusal for good is told, not thrown.
  Future<void> deliver(Email email) async {
    var admitted = email;
    for (final guard in _guards) {
      final next = await guard(admitted);
      if (next == null) return;
      admitted = next;
    }
    final addressed = admitted.from == null ? admitted.sentBy(_from) : admitted;
    final files = await _files(addressed);
    if (files == null) return;
    await _send(files.isEmpty ? addressed : addressed.withAttachments(files));
  }

  /// Hands [email] to the mailer and tells the outcome.
  ///
  /// A refusal that names some of the recipients only is told for them,
  /// and [email] goes again to the others: an address that does not exist
  /// does not cost the email to the rest. A refusal that names none of
  /// them, or all of them, is one of the whole email, so each round drops
  /// at least one recipient and the rounds end. The recipients are
  /// compared as a set: an address named both in `to` and in `cc` is one
  /// recipient, and a refusal of the message itself stays a refusal of the
  /// whole email.
  Future<void> _send(Email email) async {
    try {
      await _mailer.send(email);
    } on MailRefused catch (refusal) {
      final recipients = email.recipients.toSet();
      final refused = refusal.recipients.toSet().intersection(recipients);
      if (refused.isEmpty || refused.length == recipients.length) {
        return _tell(DeliveryRefused(email, refusal));
      }
      await _tell(DeliveryRefused(email.onlyFor(refused), refusal));
      return _send(email.onlyFor(recipients.difference(refused)));
    } on MailUnavailable catch (failure) {
      await _tell(DeliveryFailed(email, failure));
      rethrow;
    }
    await _tell(DeliverySent(email));
  }

  /// The attachments of [email] with their bytes, read from the storage for
  /// the stored files, or null when one is gone, which no retry would bring
  /// back: the email is then logged and not sent.
  Future<List<BytesAttachment>?> _files(Email email) async {
    final files = <BytesAttachment>[];
    for (final attachment in email.attachments) {
      final file = await attachment.load();
      if (file == null) {
        _log.error(
          'attachment gone from its bucket, email not sent',
          fields: {'id': email.id, 'filename': attachment.filename},
        );
        return null;
      }
      files.add(file);
    }
    return files;
  }

  /// Tells each observer [outcome], in their order.
  Future<void> _tell(DeliveryOutcome outcome) async {
    for (final observer in _observers) {
      await observer(outcome);
    }
  }
}
