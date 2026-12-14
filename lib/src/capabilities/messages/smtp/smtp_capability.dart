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
import 'package:scribe/src/capabilities/messages/smtp/address/allowed_domains.dart';
import 'package:scribe/src/capabilities/messages/smtp/address/mail_address.dart';
import 'package:scribe/src/capabilities/messages/smtp/delivery/allow_list_guard.dart';
import 'package:scribe/src/capabilities/messages/smtp/delivery/delivery.dart';
import 'package:scribe/src/capabilities/messages/smtp/delivery/delivery_callbacks.dart';
import 'package:scribe/src/capabilities/messages/smtp/delivery/delivery_log.dart';
import 'package:scribe/src/capabilities/messages/smtp/delivery/mail_event.dart';
import 'package:scribe/src/capabilities/messages/smtp/delivery/sent_marker.dart';
import 'package:scribe/src/capabilities/messages/smtp/delivery/suppression_guard.dart';
import 'package:scribe/src/capabilities/messages/smtp/drivers/smtp_mailer.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/suppression/postgres_suppression_list.dart';
import 'package:scribe/src/capabilities/messages/smtp/suppression/suppression_list.dart';
import 'package:scribe/src/capabilities/messages/smtp/testing/mail_outbox.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mail_url.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mailer.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_client.dart';
import 'package:scribe/src/capabilities/shared/job_seal.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/migrations.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The logger of mail, whose lines carry the scope `mail`.
const Logger _log = Logger('mail');

/// The mail of the server: how an email is sent, the queue it waits in, and the
/// delivery that takes it to the service.
///
/// An email must never slow the request that sends it, and must survive a
/// provider that is down. An `SmtpClient` takes the email at once and puts
/// it in [queue], from which any instance delivers it, with retries, a
/// guard against duplicates, the staging allow-list and the suppression
/// list on the way.
///
/// [open] reads the SMTP server of `MAIL_URL` and builds the delivery;
/// [queue] is the queue the emails wait in; [onSent], [onRefused] and
/// [onFailed] hear how each delivery ended; [unsuppress] lifts an address;
/// [fake] catches the emails of a test in an outbox.
///
/// A project writes none of the opening: when `MAIL_URL` is set, the
/// generated server opens it with `MAIL_FROM` and, on a staging server,
/// `MAIL_ALLOW`, gives [queue] to `QueueCapability.open`, which then
/// requires `QUEUE_URL`, and `closeOnSignal` calls [close]. The project
/// sends through the templates it declares, and reaches the members it
/// calls at run time, [unsuppress], through the class `Smtp` of its
/// `lib/gen/capabilities/smtp.dart`.
///
/// ```dart
/// await Smtp.welcome.send(account, to: MailAddress(account.email));
/// await Smtp.unsuppress(MailAddress('ada@example.com'));
/// ```
///
/// It hears the deliveries from `init`, in `main.dart`:
///
/// ```dart
/// SmtpCapability.onRefused((event) async => alerts.send('${event.template} refused'));
/// ```
abstract final class SmtpCapability {
  /// What this class holds between calls, in one object, so that
  /// [reset] forgets all of it at once.
  static _SmtpState _state = _SmtpState();

  /// Runs [callback] each time the service takes an email.
  ///
  /// The callbacks of [onSent], [onRefused] and [onFailed] run in this
  /// process, on the instance that delivered the email, right after its
  /// duplicate marker, its log line and its suppression are written, and
  /// never through a queue: a reaction that must survive a restart or be
  /// retried pushes the event to a queue of the project. Several may be
  /// given; they run one after the other, in the order they were given, each
  /// awaited. One that throws is logged as `callback failed` and the next one
  /// runs: a callback never fails a delivery, nor makes the queue try an
  /// email again. They are given once, from `init`, and may be given before
  /// [open]. An email caught by [fake] is never delivered, so it calls none.
  ///
  /// ```dart
  /// SmtpCapability.onSent((event) async => metrics.count('mail.${event.tag}'));
  /// ```
  static void onSent(Future<void> Function(MailEvent event) callback) =>
      _state.callbacks.sent.add(callback);

  /// Runs [callback] each time the service refuses an email for good, which
  /// is not tried again; `MailEvent.reason` holds its answer, every address
  /// masked.
  ///
  /// It runs as [onSent] says.
  ///
  /// ```dart
  /// SmtpCapability.onRefused((event) async => alerts.send('${event.template} refused: ${event.reason}'));
  /// ```
  static void onRefused(Future<void> Function(MailEvent event) callback) =>
      _state.callbacks.refused.add(callback);

  /// Runs [callback] each time the service cannot take an email now; the
  /// queue tries it again, so a later [onSent] may follow for the same
  /// `MailEvent.id`.
  ///
  /// It runs as [onSent] says.
  ///
  /// ```dart
  /// SmtpCapability.onFailed((event) async => metrics.count('mail.retried'));
  /// ```
  static void onFailed(Future<void> Function(MailEvent event) callback) =>
      _state.callbacks.failed.add(callback);

  /// The queue the emails wait in, consumed by every instance.
  ///
  /// A refusal for good, such as an unknown recipient, is logged and not
  /// tried again; anything else is, up to the dead-letter queue. A message
  /// may be delivered twice when an instance dies between the send and the
  /// acknowledgement, which mail lives with.
  ///
  /// Each email waits sealed by [seal], recipients, words and attachments
  /// included, since `Email.toJson` writes it so: a code or a reset link
  /// must not be readable in the broker, its dead letters or a dump of the
  /// outbox, and one that does not open is buried at once in the dead
  /// letters. The first read registers [Email] in `Models`, so that the
  /// queue can read its messages back once `QueueCapability.open` has it.
  /// Four emails go at a time per instance, a first retry ten seconds
  /// later doubles up to ten minutes, and one email has two minutes to be
  /// sent.
  static final QueueClient<Email> queue = _registered(
    QueueClientBuilder<Email>('mail')
      ..handle((message) => deliver(message.data))
      ..concurrency(4)
      ..backoff(const Duration(seconds: 10), max: const Duration(minutes: 10))
      ..timeout(const Duration(minutes: 2)),
  );

  /// [queue], once [Email] is registered with `Models`.
  static QueueClient<Email> _registered(QueueClientBuilder<Email> queue) {
    Models.register<Email>(Email.fromJson);
    return queue;
  }

  /// The seal of the emails that wait in [queue], which `Email.toJson` and
  /// `Email.fromJson` use.
  ///
  /// Throws a [BindingError] before [open].
  @internal
  static JobSeal get seal =>
      _state.seal ?? (throw BindingError('mail', 'SmtpCapability.open'));

  /// Opens the service at [url], sending as [from] unless an email names
  /// its own sender.
  ///
  /// The emails wait in [queue] sealed by the keys of
  /// `DATABASE_ENCRYPTION_KEYS` ([JobSeal.fromEnvironment]). Throws a
  /// [ConfigurationError] when [url] or [from] is not usable, or when that
  /// variable is not set or malformed, so a server never queues an email in
  /// clear. On a staging server, [allow] holds back every recipient outside
  /// its domains; production gives none.
  static void open(
    String url, {
    required String from,
    AllowedDomains? allow,
  }) {
    registerTables();
    openWith(
      SmtpMailer(MailUrl.parse(url)),
      from: _sender(from),
      allow: allow,
      suppressions: const PostgresSuppressionList(),
      seal: JobSeal.fromEnvironment(),
    );
  }

  /// Registers the tables of the suppression list, `__mail_suppressions__`
  /// under the owner `mail`, once.
  ///
  /// The tables are no migration: `DatabaseCapability.migrate` creates
  /// them at each start, before the migrations of the project, with
  /// statements of the kit that leave a database holding them as it is.
  /// The opening of this capability calls it, and so does the database
  /// program of `scribe_cli`. A second call does nothing.
  ///
  /// ```dart
  /// SmtpCapability.registerTables();
  /// ```
  static void registerTables() => Migrations.registerOwn('mail');

  /// Opens [mailer], which tests pass directly, with [suppressions] or no
  /// suppression list, sealing the emails of [queue] with [seal].
  ///
  /// Without [seal], a [JobSeal.ephemeral] seals them, which only this
  /// process opens. Unlike [open], it registers no migration. It registers
  /// [MailEvent] with `Models`, so that a callback can push it to a queue
  /// of the project, which reads it back.
  static void openWith(
    Mailer mailer, {
    required MailAddress from,
    AllowedDomains? allow,
    SuppressionList? suppressions,
    JobSeal? seal,
  }) {
    Models.register<MailEvent>(MailEvent.fromJson);
    _state.seal = seal ?? JobSeal.ephemeral();
    const marker = SentMarker();
    final suppression = suppressions == null
        ? null
        : SuppressionGuard(suppressions);
    _state.suppressions = suppressions;
    _state.delivery = Delivery(
      mailer,
      from: from,
      guards: [
        marker.admit,
        if (allow != null) AllowListGuard(allow).admit,
        ?suppression?.admit,
      ],
      observers: [
        marker.heard,
        const DeliveryLog().heard,
        ?suppression?.heard,
        _state.callbacks.heard,
      ],
    );
    _log.info('opened', fields: {'from': from.email});
  }

  /// Closes the connections of the mailer; nothing before [open].
  ///
  /// `closeOnSignal` calls it once the queues stopped, since their last
  /// jobs may still send an email.
  static Future<void> close() async => _state.delivery?.mailer.close();

  /// Catches every email sent from now on in a [MailOutbox], instead of the
  /// queue, until [reset].
  ///
  /// ```dart
  /// final outbox = SmtpCapability.fake();
  /// await Smtp.welcome.send(account, to: ada);
  /// expect(outbox.sent(Smtp.welcome).single.data, account);
  /// ```
  @visibleForTesting
  static MailOutbox fake() => _state.outbox = MailOutbox();

  /// The outbox of [fake], or null outside tests; `SmtpClient.send` reads
  /// it to choose between the outbox and the queue.
  @internal
  static MailOutbox? get outbox => _state.outbox;

  /// Whether an email sent now goes somewhere: the mail is open, or a test
  /// called [fake].
  ///
  /// `auth` reads it before it writes a code or a link that only an email
  /// can carry, so a server without `MAIL_URL` neither challenges a device
  /// nor promises a reset it cannot send.
  @internal
  static bool get sends => _state.delivery != null || _state.outbox != null;

  /// Sends [email] now, with the default sender when it names none.
  ///
  /// The handler of [queue] calls it; a route never should. Throws a
  /// [BindingError] before [open].
  @internal
  static Future<void> deliver(Email email) =>
      (_state.delivery ?? (throw BindingError('mail', 'SmtpCapability.open')))
          .deliver(
            email,
          );

  /// Lets [address] receive emails again, after a refusal had put it on the
  /// suppression list: the mailbox was created, or the refusal was a
  /// mistake of the server.
  ///
  /// Without a suppression list, it does nothing. Throws a [BindingError]
  /// before [open].
  ///
  /// ```dart
  /// await SmtpCapability.unsuppress(MailAddress('ada@example.com'));
  /// ```
  static Future<void> unsuppress(MailAddress address) async {
    if (_state.delivery == null) {
      throw BindingError('mail', 'SmtpCapability.open');
    }
    await _state.suppressions?.lift(address);
  }

  /// Forgets the service, the seal, the suppression list, the outbox of
  /// [fake] and the callbacks, for tests.
  @visibleForTesting
  static void reset() {
    _state = _SmtpState();
  }

  /// The default sender written in [raw].
  ///
  /// Throws a [ConfigurationError] naming `MAIL_FROM` when it is not an
  /// address.
  static MailAddress _sender(String raw) =>
      MailAddress.tryParse(raw) ??
      (throw ConfigurationError.invalid(
        'MAIL_FROM',
        'an address, such as Fiber <no-reply@example.com>',
      ));
}

/// What [SmtpCapability] holds between calls: the service, the seal, the
/// suppression list, the outbox of [SmtpCapability.fake] and the callbacks.
final class _SmtpState {
  /// The delivery [SmtpCapability.open] built, null before it.
  Delivery? delivery;

  /// The callbacks given to [SmtpCapability.onSent], [SmtpCapability.onRefused]
  /// and [SmtpCapability.onFailed], kept across a new [SmtpCapability.open] and
  /// forgotten by [SmtpCapability.reset].
  final DeliveryCallbacks callbacks = DeliveryCallbacks();

  /// The suppression list [SmtpCapability.unsuppress] lifts from, null without
  /// one.
  SuppressionList? suppressions;

  /// The outbox of [SmtpCapability.fake], which catches the emails instead of
  /// the queue, null outside tests.
  MailOutbox? outbox;

  /// The seal [SmtpCapability.open] or [SmtpCapability.openWith] chose, null
  /// before them.
  JobSeal? seal;
}
