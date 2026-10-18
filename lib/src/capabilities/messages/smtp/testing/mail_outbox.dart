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
import 'package:scribe/src/capabilities/messages/smtp/address/mail_address.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/smtp_client.dart';

/// The emails a test sent, caught before the queue, each with the template
/// and the data it was sent with.
///
/// A test of a feature that sends an email wants to know that the
/// right email went to the right person with the right data, not to parse
/// HTML out of a queue. The outbox keeps the typed data, so a test checks
/// `sent.data.id` rather than a link in a body.
///
/// Once `SmtpCapability.fake` has installed it, `SmtpClient.send` records each email
/// here instead of pushing it to the queue; nothing is delivered, and no
/// queue nor Valkey is needed.
///
/// ```dart
/// final outbox = SmtpCapability.fake();
/// await signUp(email: 'ada@example.com');
///
/// final sent = outbox.sent(welcome).single;
/// expect(sent.to, MailAddress('ada@example.com'));
/// expect(sent.data.email, 'ada@example.com');
/// expect(sent.email.subject, 'Welcome');
/// ```
final class MailOutbox {
  /// The emails caught, oldest first, each typed as its template's data.
  final List<SentMail<Object?>> _sent = [];

  /// The emails [template] sent, oldest first, each with its data typed as
  /// the template's.
  List<SentMail<T>> sent<T>(SmtpClient<T> template) => [
    for (final mail in _sent)
      if (identical(mail.template, template)) mail as SentMail<T>,
  ];

  /// Every email sent, whatever its template, oldest first.
  List<Email> get emails => [for (final mail in _sent) mail.email];

  /// Whether no email was sent.
  bool get isEmpty => _sent.isEmpty;

  /// Records that [template] sent [email], made of [data].
  ///
  /// `SmtpClient.send` calls it in place of the queue once the outbox is installed.
  @internal
  void record<T>(SmtpClient<T> template, T data, Email email) =>
      _sent.add(SentMail<T>(template, data, email));
}

/// One email of a [MailOutbox]: the template, its data, and the email it
/// made.
@immutable
final class SentMail<T> {
  /// The [email] [template] made of [data].
  const SentMail(this.template, this.data, this.email);

  /// The template that sent it.
  final SmtpClient<T> template;

  /// The data it was sent with, typed as its template's.
  final T data;

  /// The email as it would have entered the queue.
  final Email email;

  /// Its recipient, the one `SmtpClient.send` was given.
  MailAddress get to => email.to.single;
}
