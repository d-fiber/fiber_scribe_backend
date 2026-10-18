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
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/mail_attachment.dart';
import 'package:scribe/src/process/logging/redaction.dart';

/// The service that delivers an email: an SMTP server, or a double in a
/// test.
///
/// The delivery decides what to send and when, and the mailer only how the
/// message reaches the provider. This port keeps the two apart, so a test
/// puts a [Mailer] of its own where the server has the SMTP one.
///
/// [send] hands over one email with its attachments, and
/// answers through its exceptions: a [MailRefused] the queue does not retry, a
/// [MailUnavailable] it does. [close] ends the connections.
///
/// `SmtpCapability.open` picks the driver from the URL; a test passes its own.
///
/// ```dart
/// SmtpCapability.openWith(MemoryMailer(), from: MailAddress('no-reply@fiber.dev'));
/// ```
abstract interface class Mailer {
  /// Hands [email], whose sender is set, to the service, with its
  /// attachments, each a [BytesAttachment] the delivery has read.
  ///
  /// Throws a [MailRefused] when the service refuses it for good, and a
  /// [MailUnavailable] when it could not take it now.
  Future<void> send(Email email);

  /// Closes the connections.
  Future<void> close();
}

/// An email the service did not take, in one of two ways the queue treats
/// apart: [MailRefused], for good, and [MailUnavailable], for now.
///
/// The [message] is what the service answered, every address masked, since it
/// reaches the log.
sealed class MailException implements Exception {
  /// An exception explained by [message].
  const MailException(this.message);

  /// What the service answered, without the content of the email.
  final String message;

  @override
  String toString() => 'MailException: $message';
}

/// An email the service refused for good: a recipient it does not know, a
/// message it will not carry. Sending it again would meet the same refusal.
///
/// A refusal that comes from the service or its settings, such as a wrong
/// password or a sender it does not allow, is a [MailUnavailable] instead:
/// the email is fine, and it waits in the dead-letter queue to be sent once
/// the settings are fixed.
final class MailRefused extends MailException {
  /// A refusal explained by [message], of [recipients] when the service
  /// named which.
  const MailRefused(super.message, {this.recipients = const []});

  /// The recipients the service refused, when it said which: an SMTP server
  /// refusing a `RCPT TO`. Empty for a refusal of the message as a whole.
  ///
  /// They feed the suppression list, and never reach a log line or a
  /// callback.
  final List<MailAddress> recipients;
}

/// A service that did not answer, answered that it cannot take the email
/// now, or refused it for a reason that is not the email's own. Sending it
/// again later may work.
final class MailUnavailable extends MailException {
  /// A failure explained by [message].
  const MailUnavailable(super.message);
}

/// [reply], a service's answer, with every address it quotes masked.
///
/// Servers echo the recipient they refuse, as in `550 5.1.1
/// <ada@example.com> unknown`, and a [MailException] message ends up in the
/// log, where an address must never be written.
String withoutAddresses(String reply) =>
    reply.replaceAll(_quotedAddress, Redaction.mask);

/// An address as a service quotes it in a reply: characters without spaces,
/// brackets or quotes on each side of an `@`.
final RegExp _quotedAddress = RegExp(
  r'''[^\s<>()\[\],;:"']+@[^\s<>()\[\],;:"']+''',
);
