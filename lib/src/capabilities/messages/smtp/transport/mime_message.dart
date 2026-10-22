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

import 'dart:typed_data';

import 'package:engine/kit.dart' hide MailAddress;
import 'package:scribe/src/capabilities/messages/smtp/address/mail_address.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/mail_attachment.dart';
import 'package:scribe/src/types/values/clock.dart';

/// [email], whose sender is set, as the kit and the SMTP mailer of
/// `scribe/core` take it, its `Date` saying [at], or now.
///
/// The kit writes the text of the message, as it does for a TypeScript
/// project, so that both send the same message for the same email. The
/// bodies are UTF-8 in base64, cut in lines of 76 characters: no line is
/// ever too long, and none starts with a dot, whatever the text. A header
/// holding anything but printable ASCII is encoded as RFC 2047 words. The
/// message identifier is the identifier of the email at the domain of the
/// sender, the same for every try of it. With attachments, the message is
/// `multipart/mixed`: the body first, then each file in base64, whose
/// bytes [mimeFiles] gives in the same order.
///
/// The `Cc` header names the copies, and no header ever names a blind
/// copy, which only `RCPT TO` carries; an email without a `To` recipient
/// says `To: undisclosed-recipients:;`, as RFC 5322 shows. An email with an
/// unsubscribe address carries `List-Unsubscribe`, and
/// `List-Unsubscribe-Post: List-Unsubscribe=One-Click` too when the
/// address is `https`.
///
/// Throws a [StateError] for a stored file whose bytes were not read,
/// which the delivery always does before the mailer.
///
/// ```dart
/// final segments = mimeSegments(mimeEmail(email.sentBy(sender)));
/// ```
MimeEmail mimeEmail(Email email, {DateTime? at}) => MimeEmail(
  id: email.id,
  from: _address(email.from!),
  to: [for (final address in email.to) _address(address)],
  cc: [for (final address in email.cc) _address(address)],
  replyTo: email.replyTo == null ? null : _address(email.replyTo!),
  subject: email.subject,
  sentAt: at ?? Clock.now(),
  language: email.language?.tag,
  tag: email.tag,
  unsubscribe: email.unsubscribe?.toString(),
  text: email.text,
  html: email.html,
  attachments: [
    for (final file in email.attachments.map(_read))
      MimeAttachment(file.filename, file.contentType),
  ],
);

/// The bytes of each attachment of [email], in their order, which the
/// mailer writes in base64 after the segment of the same index.
///
/// Throws a [StateError] for a stored file whose bytes were not read, which
/// the delivery always does before the mailer.
List<Uint8List> mimeFiles(Email email) => [
  for (final attachment in email.attachments) _read(attachment).bytes,
];

/// [attachment] with its bytes.
///
/// Throws a [StateError] for a stored file whose bytes were not read.
BytesAttachment _read(MailAttachment attachment) => switch (attachment) {
  final BytesAttachment file => file,
  _ => throw StateError('${attachment.filename} was not read before sending.'),
};

/// [address] as the kit takes it.
MimeAddress _address(MailAddress address) =>
    MimeAddress(address.email, name: address.name);
