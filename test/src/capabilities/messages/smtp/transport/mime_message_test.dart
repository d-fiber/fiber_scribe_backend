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

import 'package:engine/kit.dart' show mimeSegments;
import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/src/capabilities/messages/smtp/transport/mime_message.dart';
import 'package:test/test.dart';

String _message(Email email, {DateTime? at}) {
  final files = mimeFiles(email);
  final message = StringBuffer();
  for (final (index, segment) in mimeSegments(
    mimeEmail(email, at: at),
  ).indexed) {
    message.write(segment);
    if (index >= files.length) continue;
    final bytes = files[index];
    for (var start = 0; start < bytes.length; start += 57) {
      final end = start + 57 > bytes.length ? bytes.length : start + 57;
      message.write('${base64.encode(bytes.sublist(start, end))}\r\n');
    }
  }
  return '$message';
}

void main() {
  final email = Email(
    to: [MailAddress('ada@example.com')],
    subject: 'Votre code de connexion à Fiber, valable dix minutes seulement',
    text: 'Bonjour,\n.\nvotre code est 123456.',
    html: '<p>Bonjour</p>',
    from: MailAddress('no-reply@fiber.dev', name: 'Équipe Fiber'),
  );
  final message = _message(email, at: DateTime.utc(2026, 10, 1, 7, 5, 9));
  final lines = message.split('\r\n');

  test('ends every line with CRLF and keeps them short', () {
    expect(message.replaceAll('\r\n', '').contains('\n'), isFalse);
    expect(lines.every((line) => line.length <= 78), isTrue);
  });

  test('encodes a header outside ASCII as RFC 2047 words', () {
    final subject = message.substring(
      message.indexOf('Subject: '),
      message.indexOf('\r\nDate:'),
    );
    final words = RegExp(
      r'=\?utf-8\?B\?([^?]+)\?=',
    ).allMatches(subject).map((m) => utf8.decode(base64.decode(m[1]!))).join();
    expect(words, email.subject);
    expect(message, contains('From: =?utf-8?B?'));
    expect(message, contains('<no-reply@fiber.dev>'));
  });

  test('carries both bodies in base64, so no line starts with a dot', () {
    expect(message, contains('multipart/alternative'));
    expect(lines.where((line) => line.startsWith('.')), isEmpty);
    expect(message, contains(base64.encode(utf8.encode('<p>Bonjour</p>'))));
  });

  test('names the copies in Cc and never a blind copy', () {
    final copied = _message(
      Email(
        to: [MailAddress('ada@example.com')],
        cc: [MailAddress('grace@example.com', name: 'Grace')],
        bcc: [MailAddress('auditor@example.com')],
        subject: 'News',
        text: 'Hi',
        from: MailAddress('no-reply@fiber.dev'),
      ),
    );

    expect(copied, contains('To: ada@example.com\r\n'));
    expect(copied, contains('Cc: Grace <grace@example.com>\r\n'));
    expect(copied, isNot(contains('auditor')));
    expect(copied.toLowerCase(), isNot(contains('bcc')));
  });

  test('says undisclosed recipients when only blind copies are left', () {
    final blind = _message(
      Email(
        to: const [],
        bcc: [MailAddress('auditor@example.com')],
        subject: 'News',
        text: 'Hi',
        from: MailAddress('no-reply@fiber.dev'),
      ),
    );

    expect(blind, contains('To: undisclosed-recipients:;\r\n'));
    expect(blind, isNot(contains('auditor')));
  });

  test(
    'offers one-click unsubscribe for https, the header alone for mailto',
    () {
      String withAddress(String address) => _message(
        Email(
          to: [MailAddress('ada@example.com')],
          subject: 'News',
          text: 'Hi',
          from: MailAddress('no-reply@fiber.dev'),
          unsubscribe: Uri.parse(address),
        ),
      );
      final https = withAddress('https://app.example.com/u?t=abc');
      final mailto = withAddress('mailto:unsubscribe@fiber.dev?subject=stop');

      expect(
        https,
        contains('List-Unsubscribe: <https://app.example.com/u?t=abc>\r\n'),
      );
      expect(
        https,
        contains('List-Unsubscribe-Post: List-Unsubscribe=One-Click\r\n'),
      );
      expect(
        mailto,
        contains(
          'List-Unsubscribe: <mailto:unsubscribe@fiber.dev?subject=stop>\r\n',
        ),
      );
      expect(mailto, isNot(contains('List-Unsubscribe-Post')));
      expect(message, isNot(contains('List-Unsubscribe')));
    },
  );

  test('dates the message and names it at the sender domain', () {
    expect(message, contains('Date: Thu, 01 Oct 2026 07:05:09 +0000'));
    expect(message, contains('Message-ID: <${email.id}@fiber.dev>'));
    expect(
      _message(email),
      contains('Message-ID: <${email.id}@fiber.dev>'),
      reason: 'every try of an email carries the same Message-ID',
    );
  });

  test('says its language when it has one', () {
    expect(message, isNot(contains('Content-Language')));
    final french = Email(
      to: [MailAddress('ada@example.com')],
      subject: 'Bonjour',
      text: 'Bonjour',
      from: MailAddress('no-reply@fiber.dev'),
      language: MailLanguage.french,
    );
    expect(_message(french), contains('Content-Language: fr\r\n'));
  });

  test('wraps the bodies and each file in a mixed message', () {
    final mixed = _message(
      email.withAttachments([
        MailAttachment(
          Uint8List.fromList(utf8.encode('%PDF-1.7')),
          filename: 'facture été.pdf',
          contentType: 'application/pdf',
        ),
      ]),
    );
    expect(mixed, contains('Content-Type: multipart/mixed;'));
    expect(mixed, contains('Content-Type: multipart/alternative;'));
    expect(mixed, contains("filename*=UTF-8''facture%20%C3%A9t%C3%A9.pdf"));
    expect(mixed, contains(base64.encode(utf8.encode('%PDF-1.7'))));
    expect(message, isNot(contains('multipart/mixed')));
    final plain = _message(
      email.withAttachments([
        MailAttachment(
          Uint8List(3),
          filename: 'invoice.pdf',
          contentType: 'application/pdf',
        ),
      ]),
    );
    expect(plain, contains('filename="invoice.pdf"'));
  });

  test('carries the tag in the header Amazon SES reads, and only then', () {
    final tagged = Email(
      to: email.to,
      subject: email.subject,
      text: email.text,
      from: email.from,
      tag: 'onboarding',
    );

    expect(
      _message(tagged),
      contains('X-SES-MESSAGE-TAGS: tag=onboarding\r\n'),
    );
    expect(message, isNot(contains('X-SES-MESSAGE-TAGS')));
  });

  test('says it was sent by a machine, so autoresponders keep quiet', () {
    expect(lines, contains('Auto-Submitted: auto-generated'));
  });
}
