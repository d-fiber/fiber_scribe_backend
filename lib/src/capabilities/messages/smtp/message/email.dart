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
import 'package:scribe/src/capabilities/messages/smtp/message/mail_attachment.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/mail_language.g.dart';
import 'package:scribe/src/capabilities/messages/smtp/smtp_capability.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/models/json_model.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// An email to send: who to, what it says, in what forms, and what it carries.
///
/// Between `SmtpClient.send` and the service, an email waits in a queue,
/// possibly retried on another instance. It is therefore a `JsonModel` that writes
/// itself to JSON and reads itself back unchanged, with an identifier that
/// stays the same through every try, so that a retry is recognised. Its
/// JSON is sealed by `SmtpCapability.seal`, since every place it goes, the
/// broker, the dead letters and `__queue_outbox__`, must not hold a code
/// or a link in clear.
///
/// It holds the recipients, the subject, the text and the optional HTML, the
/// sender and where replies go, the template, tag and language it came from,
/// and its attachments with their bytes. It refuses at construction what would
/// break its headers: a subject on two lines, no recipient or more than fifty,
/// an empty text. The text is required and the HTML optional: a client that
/// does not show HTML, and the filters that score a message, read the text.
///
/// A project does not build one; `SmtpClient` renders it and `SmtpClient.send`
/// queues it. A test reads it from the outbox:
///
/// ```dart
/// final email = SmtpCapability.fake().sent(welcome).single.email;
/// expect(email.subject, 'Welcome');
/// ```
@immutable
final class Email extends JsonModel {
  /// An email to [to], with copies to [cc] and blind copies to [bcc],
  /// about [subject], saying [text].
  ///
  /// [to] may be empty when [cc] or [bcc] is not. [from] defaults to the
  /// address `SmtpCapability.open` was given, and [id] to a new
  /// identifier. Throws an [ArgumentError] for an [id] that is not a UUID
  /// version 7 in lower case, since it goes into the `Message-ID` header
  /// and a line break there would add a header, for no recipient or more than
  /// 50 in the three lists together, an empty text, a subject that is
  /// empty, holds a line break or is longer than 200 characters, an
  /// [unsubscribe] address that is not `https` or `mailto` or would break
  /// its header, or a [tag] that is not 1 to 256 letters, digits,
  /// underscores or dashes.
  Email({
    required List<MailAddress> to,
    required this.subject,
    required this.text,
    List<MailAddress> cc = const [],
    List<MailAddress> bcc = const [],
    this.html,
    this.from,
    this.replyTo,
    this.unsubscribe,
    this.template,
    this.tag,
    this.language,
    List<MailAttachment> attachments = const [],
    String? id,
  }) : to = List.unmodifiable(to),
       cc = List.unmodifiable(cc),
       bcc = List.unmodifiable(bcc),
       attachments = List.unmodifiable(attachments),
       id = id ?? Identifier.next() {
    if (!Identifier.isValid(this.id)) {
      throw ArgumentError.value(
        this.id,
        'id',
        'must be a UUID version 7 in lower case',
      );
    }
    final count = to.length + cc.length + bcc.length;
    if (count == 0 || count > maxRecipients) {
      throw ArgumentError.value(
        count,
        'to',
        'must hold 1 to $maxRecipients addresses with cc and bcc',
      );
    }
    if (unsubscribe case final address? when !_unsubscribable(address)) {
      throw ArgumentError.value(
        address,
        'unsubscribe',
        'must be an https or mailto address of at most 900 printable '
            'characters, without <, > or a space',
      );
    }
    if (subject.isEmpty ||
        subject.length > 200 ||
        subject.contains(RegExp(r'[\r\n]'))) {
      throw ArgumentError.value(
        subject,
        'subject',
        'must be 1 to 200 characters on one line',
      );
    }
    if (text.isEmpty) throw ArgumentError.value(text, 'text', 'is empty');
    if (tag case final tag? when !_tagShape.hasMatch(tag)) {
      throw ArgumentError.value(
        tag,
        'tag',
        'must be 1 to 256 letters, digits, underscores or dashes',
      );
    }
  }

  /// The email written in [json] by [toJson], once `SmtpCapability.seal`
  /// opens it.
  ///
  /// Throws a [BindingError] before `SmtpCapability.open`, an
  /// `UnknownSealKey` for a JSON sealed under a key the seal does not hold,
  /// and a [FormatException] for one that does not open otherwise.
  factory Email.fromJson(Map<String, Object?> json) =>
      Email._read(SmtpCapability.seal.openJson(json, _queue));

  /// The email [json] holds in clear.
  factory Email._read(Map<String, Object?> json) => Email(
    id: json['id'] as String?,
    to: _addresses(json['to']),
    cc: _addresses(json['cc']),
    bcc: _addresses(json['bcc']),
    unsubscribe: switch (json['unsubscribe']) {
      final String address => Uri.parse(address),
      _ => null,
    },
    subject: json['subject']! as String,
    text: json['text']! as String,
    html: json['html'] as String?,
    from: switch (json['from']) {
      final String address => MailAddress.parse(address),
      _ => null,
    },
    replyTo: switch (json['reply_to']) {
      final String address => MailAddress.parse(address),
      _ => null,
    },
    template: json['template'] as String?,
    tag: json['tag'] as String?,
    language: switch (json['language']) {
      final String tag => MailLanguage.fromTag(tag),
      _ => null,
    },
    attachments: [
      for (final attachment
          in json['attachments'] as List<Object?>? ?? const [])
        MailAttachment.fromJson(attachment! as Map<String, Object?>),
    ],
  );

  /// The addresses of the list [json] holds, none when it holds nothing.
  static List<MailAddress> _addresses(Object? json) => [
    for (final address in json as List<Object?>? ?? const [])
      MailAddress.parse(address! as String),
  ];

  /// Whether [address] may go into the `List-Unsubscribe` header: `https`,
  /// which RFC 8058 asks for a click without confirmation, or `mailto`, in
  /// at most 900 printable characters without `<`, `>` or a space, so that
  /// it can neither close its angle brackets nor add a header, and the
  /// header stays under the 998 characters of a line.
  static bool _unsubscribable(Uri address) {
    final text = '$address';
    return (address.isScheme('https') && address.host.isNotEmpty ||
            address.isScheme('mailto') && address.path.isNotEmpty) &&
        text.length <= 900 &&
        RegExp(r'^[\x21-\x7e]+$').hasMatch(text) &&
        !text.contains(RegExp('[<>]'));
  }

  /// The shape of a tag, the name of a value of a `MailTag` enum, checked
  /// again here since the tag goes into a header of the message and an
  /// email read back from the queue did not pass through its template.
  static final RegExp _tagShape = RegExp(r'^[A-Za-z0-9_-]{1,256}$');

  /// The most recipients one email takes, the lowest limit among the
  /// services it may go through.
  static const int maxRecipients = 50;

  /// The identifier of this email, a UUID version 7 given when it is
  /// rendered and kept through the queue and its retries.
  ///
  /// It keys the marker that stops a retry from sending an email the
  /// service already took, and makes the `Message-ID` of an SMTP message,
  /// so that a duplicate that still gets through is recognisable.
  final String id;

  /// The recipients the `To` header names, empty only when [cc] or [bcc]
  /// is not.
  final List<MailAddress> to;

  /// The recipients of a copy, which the `Cc` header names.
  final List<MailAddress> cc;

  /// The recipients of a blind copy, which only the envelope of the SMTP
  /// session names: no header of the message carries them, so no other
  /// recipient learns who they are.
  final List<MailAddress> bcc;

  /// Every recipient, [to], [cc] and [bcc] in this order, 1 to
  /// [maxRecipients]: those the guards of the delivery check and the
  /// session names in `RCPT TO`.
  List<MailAddress> get recipients => [...to, ...cc, ...bcc];

  /// Where a recipient stops receiving these emails, written in the
  /// `List-Unsubscribe` header, or null for an email that is not sent in
  /// bulk, such as a sign-in code.
  ///
  /// An `https` address also gets `List-Unsubscribe-Post:
  /// List-Unsubscribe=One-Click` (RFC 8058): Gmail and Yahoo ask both of a
  /// sender of bulk mail, and unsubscribe with one click by a `POST` to the
  /// address, which the project serves without asking to confirm. A
  /// `mailto` address gets the header alone.
  final Uri? unsubscribe;

  /// The subject, 1 to 200 characters on one line.
  final String subject;

  /// The message in plain text, never empty.
  final String text;

  /// The message in HTML, or null for text only.
  final String? html;

  /// The sender, or null for the default sender.
  final MailAddress? from;

  /// Where replies go, or null for the sender.
  final MailAddress? replyTo;

  /// The name of the template that rendered this email, or null for an
  /// email built directly.
  final String? template;

  /// The name of the tag of that template, or null.
  ///
  /// Only the name travels: the tag is a value of an enum of the project,
  /// which mail cannot build back.
  final String? tag;

  /// The files this email carries, with their bytes, in their order.
  final List<MailAttachment> attachments;

  /// The language this email is written in, which it says in its
  /// `Content-Language`, or null when it uses the default words.
  final MailLanguage? language;

  /// This email with [from] as its sender.
  Email sentBy(MailAddress from) => _copy(from: from);

  /// This email for the recipients of [kept] only, each left in the list it
  /// was in, with the same identifier.
  ///
  /// The guards of the delivery call it with the recipients they let
  /// through. Throws an [ArgumentError] when [kept] holds none of them.
  @internal
  Email onlyFor(Set<MailAddress> kept) => _copy(
    to: to.where(kept.contains).toList(),
    cc: cc.where(kept.contains).toList(),
    bcc: bcc.where(kept.contains).toList(),
  );

  /// This email with [attachments], the same in every other way.
  @internal
  Email withAttachments(List<MailAttachment> attachments) =>
      _copy(attachments: attachments);

  /// This email with [to], [cc], [bcc], [from] or [attachments] in place of
  /// its own, the same in every other way.
  Email _copy({
    List<MailAddress>? to,
    List<MailAddress>? cc,
    List<MailAddress>? bcc,
    MailAddress? from,
    List<MailAttachment>? attachments,
  }) => Email(
    id: id,
    to: to ?? this.to,
    cc: cc ?? this.cc,
    bcc: bcc ?? this.bcc,
    subject: subject,
    text: text,
    html: html,
    from: from ?? this.from,
    replyTo: replyTo,
    unsubscribe: unsubscribe,
    template: template,
    tag: tag,
    language: language,
    attachments: attachments ?? this.attachments,
  );

  /// The name of the queue an email waits in, the associated data of its
  /// seal, so that the JSON of an SMS does not open as an email.
  static const String _queue = 'mail';

  /// This email as the queue carries it, sealed by `SmtpCapability.seal`:
  /// `{"sealed": "<key>.<ciphertext>"}`, which says nothing of its
  /// recipients, its words or its files.
  ///
  /// Throws a [BindingError] before `SmtpCapability.open`.
  @override
  Map<String, Object?> toJson() =>
      SmtpCapability.seal.sealJson(_plainJson(), _queue);

  /// This email in clear, as [Email._read] reads it.
  Map<String, Object?> _plainJson() => {
    'id': id,
    'to': [for (final address in to) '$address'],
    if (cc.isNotEmpty) 'cc': [for (final address in cc) '$address'],
    if (bcc.isNotEmpty) 'bcc': [for (final address in bcc) '$address'],
    if (unsubscribe != null) 'unsubscribe': '$unsubscribe',
    'subject': subject,
    'text': text,
    if (html != null) 'html': html,
    if (from != null) 'from': '$from',
    if (replyTo != null) 'reply_to': '$replyTo',
    if (template != null) 'template': template,
    if (tag != null) 'tag': tag,
    if (language != null) 'language': language!.tag,
    if (attachments.isNotEmpty)
      'attachments': [
        for (final attachment in attachments) attachment.toJson(),
      ],
  };
}
