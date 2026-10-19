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

import 'dart:convert';
import 'dart:typed_data';

import 'package:engine/kit.dart' hide MailAddress;
import 'package:scribe/src/capabilities/messages/smtp/address/mail_address.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/mail_attachment.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The lines of [email], whose sender is set, as the RFC 5322 message an
/// SMTP server takes, each to be ended by CRLF.
///
/// The kit of `scribe/core` writes the text of the message, as it does for
/// a TypeScript project, so that both send the same message for the same
/// email. The bodies are UTF-8 in base64, cut in lines of 76 characters: no
/// line is ever too long, and none starts with a dot, whatever the text. A
/// header holding anything but printable ASCII is encoded as RFC 2047
/// words, short enough that a header line stays within 78 characters. The
/// message identifier is the identifier of the email at the domain of the
/// sender, the same for every try of it. With attachments, the message is
/// `multipart/mixed`: the body first, then each file in base64. The `Date`
/// header says [at], or now.
///
/// The lines come one at a time, as they are read: the session writes them
/// to the server in chunks, and the bytes of each file never cross into the
/// kit, which leaves a place for them between two segments of its text.
/// They are encoded here, one line at a time, so a file of 10 MiB is held
/// once, as its bytes, and never again as the 13 MiB of its base64 or as
/// the whole message.
///
/// The `Cc` header names the copies, and no header ever names a blind
/// copy, which only `RCPT TO` carries; an email without a `To` recipient
/// says `To: undisclosed-recipients:;`, as RFC 5322 shows. An email with an
/// unsubscribe address carries `List-Unsubscribe`, and
/// `List-Unsubscribe-Post: List-Unsubscribe=One-Click` too when the
/// address is `https`.
///
/// Throws a [StateError] for a stored file whose bytes were not read, which
/// the delivery always does before the mailer.
///
/// ```dart
/// final message = '${mimeLines(email.sentBy(sender)).join('\r\n')}\r\n';
/// ```
Iterable<String> mimeLines(Email email, {DateTime? at}) sync* {
  final files = [for (final attachment in email.attachments) _read(attachment)];
  final segments = mimeSegments(
    MimeEmail(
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
        for (final file in files)
          MimeAttachment(file.filename, file.contentType),
      ],
    ),
  );
  for (final (index, segment) in segments.indexed) {
    yield* _lines(segment);
    if (index < files.length) yield* _base64Lines(files[index].bytes);
  }
}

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

/// The lines of [segment], each ended by CRLF in the kit's text, without
/// their CRLF.
Iterable<String> _lines(String segment) {
  final body = segment.endsWith('\r\n')
      ? segment.substring(0, segment.length - 2)
      : segment;
  return segment.isEmpty ? const <String>[] : body.split('\r\n');
}

/// [bytes] in base64, in lines of 76 characters, the last one shorter,
/// encoded one line at a time.
///
/// Each line is the encoding of 57 bytes of its own, the same text as the
/// encoding of the whole cut in lines, without that whole: for a file of
/// 10 MiB, the 13 MiB of one long string are never made.
Iterable<String> _base64Lines(Uint8List bytes) sync* {
  for (var start = 0; start < bytes.length; start += 57) {
    yield base64.encode(
      Uint8List.sublistView(
        bytes,
        start,
        start + 57 > bytes.length ? bytes.length : start + 57,
      ),
    );
  }
}
