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

import 'dart:io';

import 'package:engine/services.dart';
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mail_url.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mailer.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mime_message.dart';

/// A [Mailer] on an SMTP server, which every provider offers.
///
/// The dialogue runs in Rust (`scribe/core/services`, « Le courriel par
/// SMTP »), the same for every language. Opening a session costs the
/// greeting, `EHLO`, the TLS handshake of `STARTTLS`, a second `EHLO` and
/// `AUTH`, several round trips before the first byte of the email, and
/// more than the email itself. A session that delivered an email is
/// therefore kept for the next one, up to four of them, for ten seconds
/// and a hundred emails at most: a burst of emails, a notification to a
/// thousand accounts, goes through a few connections, and a quiet server
/// holds none for long. A kept session the server closed meanwhile fails
/// before the message is sent, and the email goes through a new session
/// at once, so that a stale connection never costs a retry of the queue.
///
/// Over `smtp://`, the server must offer `STARTTLS`, and nothing is sent in
/// the clear when it does not: the try fails as a [MailUnavailable]. The
/// reply codes decide the exception. A 5xx on the message, and a 5xx of the
/// class `5.1` on a recipient, an address that does not exist, are a
/// [MailRefused], the second naming the recipients refused. Any other 5xx
/// on a recipient, such as a relay denied, and a 5xx before them, on the
/// greeting, the password or the sender, say the server or its settings
/// are wrong, not the email, so they are a [MailUnavailable], like a 4xx, a
/// timeout or a broken connection: the email is tried again and ends in the
/// dead-letter queue instead of being dropped while the settings are fixed.
///
/// `SmtpCapability.open` builds one for an `smtp://` or `smtps://` address, and
/// `SmtpCapability.close` closes the sessions it keeps.
///
/// ```dart
/// final mailer = SmtpMailer(MailUrl.parse('smtp://user:secret@smtp.example.com'));
/// await mailer.send(email.sentBy(sender));
/// await mailer.close();
/// ```
final class SmtpMailer implements Mailer {
  /// A mailer on the server [url] names, each exchange bounded by
  /// [timeout] and each email by [limit].
  ///
  /// [acceptAnyCertificate] accepts a certificate the system does not
  /// trust, still checking that the server holds its key; it exists for
  /// tests against a server that draws its own certificate, as Mailpit
  /// does.
  ///
  /// The [limit] of 50 seconds keeps an email from going on long after the
  /// queue stopped waiting for it, sent a second time by the retry while
  /// the first send is still under way: the queue `mail` gives an email two
  /// minutes, and fifty seconds leave room for the files read before, and
  /// for the second send the delivery makes to the recipients left after a
  /// refusal of the others.
  SmtpMailer(
    MailUrl url, {
    Duration timeout = const Duration(seconds: 30),
    Duration limit = const Duration(seconds: 50),
    @visibleForTesting bool acceptAnyCertificate = false,
  }) : _handle = SmtpMailerHandle(
         host: url.host,
         port: url.port,
         protection: switch (url.security) {
           SmtpSecurity.implicitTls => SmtpProtection.implicitTls,
           SmtpSecurity.startTls => SmtpProtection.startTls,
           SmtpSecurity.none => SmtpProtection.none,
         },
         hostname: Platform.localHostname,
         user: url.username,
         password: url.password,
         timeout: timeout,
         limit: limit,
         acceptAnyCertificate: acceptAnyCertificate,
       );

  /// The mailer in Rust.
  final SmtpMailerHandle _handle;

  /// Sends [email] on a kept session, or on a new one.
  ///
  /// Throws a [StateError] for a stored file whose bytes were not read.
  @override
  Future<void> send(Email email) async {
    final recipients = email.recipients;
    final files = mimeFiles(email);
    try {
      await _handle.send(
        sender: email.from!.email,
        recipients: [for (final address in recipients) address.email],
        email: mimeEmail(email),
        files: files,
      );
    } on SmtpSendRefused catch (refusal) {
      throw MailRefused(
        refusal.message,
        recipients: [for (final index in refusal.recipients) recipients[index]],
      );
    } on SmtpSendUnavailable catch (failure) {
      throw MailUnavailable(failure.message);
    }
  }

  /// Closes the sessions kept; the next [send] opens a new one.
  @override
  Future<void> close() => _handle.close();
}
