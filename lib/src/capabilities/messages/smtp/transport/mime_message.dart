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

import 'package:scribe/src/capabilities/messages/smtp/address/mail_address.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/mail_attachment.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The `Auto-Submitted` value of every email, sent by the server and not by
/// a person, so that an autoresponder does not answer it (RFC 3834).
const String autoSubmitted = 'auto-generated';

/// The lines of [email], whose sender is set, as the RFC 5322 message an
/// SMTP server takes, each to be ended by CRLF.
///
/// The lines come one at a time, as they are read: the session writes them
/// to the server in chunks, so a file of 10 MiB is held once, as its bytes,
/// and never again as the 13 MiB of its base64 or as the whole message.
///
/// The bodies are UTF-8 in base64, cut in lines of 76 characters: no line
/// is ever too long, and none starts with a dot, whatever the text. A
/// header holding anything but printable ASCII is encoded as RFC 2047
/// words, short enough that a header line stays within 78 characters. The
/// message identifier is the identifier of the email at the domain of the
/// sender, the same for every try of it. With attachments, the message is
/// `multipart/mixed`: the body first, then each file in base64. The `Date`
/// header says [at], or now.
///
/// The `Cc` header names the copies, and no header ever names a blind
/// copy, which only `RCPT TO` carries; an email without a `To` recipient
/// says `To: undisclosed-recipients:;`, as RFC 5322 shows. An email with an
/// unsubscribe address carries `List-Unsubscribe`, and
/// `List-Unsubscribe-Post: List-Unsubscribe=One-Click` too when the
/// address is `https`.
///
/// ```dart
/// final message = '${mimeLines(email.sentBy(sender)).join('\r\n')}\r\n';
/// ```
Iterable<String> mimeLines(Email email, {DateTime? at}) sync* {
  final from = email.from!;
  final boundary = 'fiber-${Identifier.next()}';
  final headers = [
    'From: ${addressHeader(from)}',
    if (email.to.isEmpty)
      'To: undisclosed-recipients:;'
    else
      'To: ${email.to.map(addressHeader).join(', ')}',
    if (email.cc.isNotEmpty) 'Cc: ${email.cc.map(addressHeader).join(', ')}',
    if (email.replyTo != null) 'Reply-To: ${addressHeader(email.replyTo!)}',
    'Subject: ${_header(email.subject)}',
    'Date: ${_date((at ?? Clock.now()).toUtc())}',
    'Message-ID: <${email.id}@${from.domain}>',
    'MIME-Version: 1.0',
    'Auto-Submitted: $autoSubmitted',
    if (email.language != null) 'Content-Language: ${email.language!.tag}',
    if (email.tag != null) 'X-SES-MESSAGE-TAGS: tag=${email.tag}',
    if (email.unsubscribe case final address?) ...[
      'List-Unsubscribe: <$address>',
      if (address.isScheme('https'))
        'List-Unsubscribe-Post: List-Unsubscribe=One-Click',
    ],
  ];
  final body = email.html == null
      ? _part('text/plain', email.text)
      : [
          'Content-Type: multipart/alternative;',
          ' boundary="$boundary"',
          '',
          '--$boundary',
          ..._part('text/plain', email.text),
          '--$boundary',
          ..._part('text/html', email.html!),
          '--$boundary--',
        ];
  yield* headers;
  if (email.attachments.isEmpty) {
    yield* body;
    return;
  }
  final mixed = 'fiber-mixed-${Identifier.next()}';
  yield 'Content-Type: multipart/mixed;';
  yield ' boundary="$mixed"';
  yield '';
  yield '--$mixed';
  yield* body;
  for (final file in email.attachments) {
    yield '--$mixed';
    yield* _attachment(file);
  }
  yield '--$mixed--';
}

/// The part that carries [attachment]: its type and name, then its bytes in
/// base64, in lines of 76 characters.
///
/// Throws a [StateError] for a stored file whose bytes were not read, which
/// the delivery always does before the mailer.
Iterable<String> _attachment(MailAttachment attachment) sync* {
  final file = switch (attachment) {
    final BytesAttachment file => file,
    _ => throw StateError(
      '${attachment.filename} was not read before sending.',
    ),
  };
  yield 'Content-Type: ${file.contentType};';
  yield ' ${_parameter('name', file.filename)}';
  yield 'Content-Disposition: attachment;';
  yield ' ${_parameter('filename', file.filename)}';
  yield 'Content-Transfer-Encoding: base64';
  yield '';
  yield* _base64Lines(file.bytes);
}

/// The header parameter [name] holding [value]: quoted when it is plain
/// ASCII without a quote or a backslash, encoded as RFC 2231 `name*=` in
/// UTF-8 otherwise, which every current client reads.
String _parameter(String name, String value) =>
    _printable.hasMatch(value) && !value.contains(RegExp(r'["\\]'))
    ? '$name="$value"'
    : "$name*=UTF-8''${Uri.encodeComponent(value)}";

/// The part of [body], of [type], in UTF-8 and base64, in lines of 76
/// characters.
List<String> _part(String type, String body) => [
  'Content-Type: $type; charset=utf-8',
  'Content-Transfer-Encoding: base64',
  '',
  ..._base64Lines(utf8.encode(body)),
];

/// [address] as a header writes it: the name quoted when it holds a
/// special character, and encoded as RFC 2047 words, folded at 78
/// characters, when it leaves printable ASCII.
String addressHeader(MailAddress address) => address.name == null
    ? address.email
    : '${_phrase(address.name!)} <${address.email}>';

/// [name] as the display name of an address: as it is when it holds only safe
/// characters, quoted when it holds others, and encoded as RFC 2047 words when
/// it is not ASCII.
String _phrase(String name) {
  if (!_printable.hasMatch(name)) return _header(name);
  return RegExp(r'^[A-Za-z0-9 !#$%&*+/=?^_`{|}~-]+$').hasMatch(name)
      ? name
      : '"${name.replaceAll(r'\', r'\\')}"';
}

/// [value] as a header value: as it is when it is printable ASCII, otherwise as
/// RFC 2047 words of at most 39 bytes, one per line, so that a header line
/// stays within 78 characters.
String _header(String value) {
  if (_printable.hasMatch(value)) return value;
  final words = <String>[];
  final bytes = <int>[];
  for (final rune in value.runes) {
    final encoded = utf8.encode(String.fromCharCode(rune));
    if (bytes.length + encoded.length > 39) {
      words.add('=?utf-8?B?${base64.encode(bytes)}?=');
      bytes.clear();
    }
    bytes.addAll(encoded);
  }
  words.add('=?utf-8?B?${base64.encode(bytes)}?=');
  return words.join('\r\n ');
}

/// Printable ASCII, the only characters a header carries as they are.
final RegExp _printable = RegExp(r'^[\x20-\x7e]*$');

/// [bytes] in base64, in lines of 76 characters, the last one shorter,
/// encoded one line at a time.
///
/// Each line is the encoding of 57 bytes of its own, the same text as the
/// encoding of the whole cut in lines, without that whole: for a file of
/// 10 MiB, the 13 MiB of one long string are never made.
Iterable<String> _base64Lines(List<int> bytes) sync* {
  final view = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  for (var start = 0; start < view.length; start += 57) {
    yield base64.encode(
      Uint8List.sublistView(
        view,
        start,
        start + 57 > view.length ? view.length : start + 57,
      ),
    );
  }
}

/// [at] as the `Date` header writes it, in UTC: `Thu, 01 Oct 2026 07:05:09
/// +0000`.
String _date(DateTime at) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  String two(int value) => value.toString().padLeft(2, '0');
  return '${days[at.weekday - 1]}, ${two(at.day)} ${months[at.month - 1]} ${at.year} '
      '${two(at.hour)}:${two(at.minute)}:${two(at.second)} +0000';
}
