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
import 'package:scribe/src/capabilities/messages/smtp/message/mail_attachment.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/mail_language.g.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/mail_tag.dart';
import 'package:scribe/src/capabilities/messages/smtp/smtp_capability.dart';
import 'package:scribe/src/capabilities/shared/declaration_seal.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// An email the project writes once and sends with different data.
///
/// The words and the look of an email belong to the product, and the
/// data that fills them changes with each send. A template keeps the two
/// apart: written once, in the project, typed by its data, so that a send
/// with the wrong data does not compile.
///
/// A template holds a name, unique in the project, which tags, tests and
/// previews refer to, and the words its [SmtpClientBuilder] was given by
/// cascade: a subject and a text computed from the data, then an HTML
/// version, translations, a tag, attachments, an unsubscribe address and
/// a sample. A template lives
/// in the project, never in a package. Text that comes from a person goes
/// through `htmlEscape` of `dart:convert` before it enters the HTML, or it
/// could add markup to the message.
///
/// A project declares it as a top-level function annotated `@smtp`, whose
/// name, in kebab case, names the template, and which configures a
/// [SmtpClientBuilder] by cascade: the generator of `scribe_cli` writes
/// `Smtp.welcome` in `lib/gen/capabilities/smtp.dart`, typed by the return
/// of the function, and [send] queues an email from anywhere once the mail
/// is open.
///
/// ```dart
/// @smtp
/// SmtpClient<Account> welcome(SmtpClientBuilder<Account> m) => m
///   ..subject((account) => 'Welcome ${account.name}')
///   ..text((account) => 'Your account is ready.')
///   ..html((account) => '<p>Your account is ready.</p>');
///
/// await Smtp.welcome.send(account, to: MailAddress(account.email));
/// ```
final class SmtpClient<T> {
  /// A template named [name], which only [SmtpClientBuilder.new] builds.
  ///
  /// Throws an [ArgumentError] for a name that is not 3 to 63 lowercase
  /// letters, digits or dashes starting with a letter.
  SmtpClient._(this.name) {
    if (!_name.hasMatch(name)) {
      throw ArgumentError.value(
        name,
        'name',
        'must be 3 to 63 lowercase letters, digits or dashes, starting with a letter',
      );
    }
  }

  /// A valid name: 3 to 63 lowercase letters, digits or dashes, starting
  /// with a letter.
  static final RegExp _name = RegExp(r'^[a-z][a-z0-9-]{2,62}$');

  /// The name of this template, unique in the project.
  final String name;

  /// The subject of each email, from its data, on one line, or null until
  /// [SmtpClientBuilder.subject] gives it.
  String Function(T data)? _subject;

  /// The plain text of each email, from its data, or null until
  /// [SmtpClientBuilder.text] gives it.
  String Function(T data)? _text;

  /// The HTML of each email, from its data, or null for text only.
  String Function(T data)? _html;

  /// The translations of this template, by language.
  final Map<MailLanguage, _Translation<T>> _translations = {};

  /// The attachments of each email, from its data, in their order.
  final List<MailAttachment Function(T data)> _attachments = [];

  /// The tag of every email of this template, or null.
  MailTag? _tag;

  /// The data of an example email, for [preview], or null.
  T Function()? _sample;

  /// Where a recipient of each email unsubscribes, from its data, or null
  /// for emails without a `List-Unsubscribe` header.
  Uri Function(T data)? _unsubscribe;

  /// The guard that refuses a setting given twice, or after this template
  /// sent an email.
  late final DeclarationSeal _seal = DeclarationSeal(
    'template',
    name,
    sealed: 'has sent an email',
  );

  /// Renders this template with [data] for [to], with a copy to each of
  /// [cc] and a blind copy to each of [bcc], and pushes the email to the
  /// queue of the mail, sealed, to be sent by the next free instance.
  ///
  /// A blind copy is named only in the envelope of the SMTP session, never
  /// in a header, so neither [to] nor [cc] learn who received one.
  /// The attachments wait in the queue with the email: the bytes of those
  /// built with them, in base64, and a reference for the stored files,
  /// found here in the index of the storage and read when the email
  /// leaves. After `SmtpCapability.fake`, the email goes to the outbox
  /// instead of the queue. The first send seals this template.
  ///
  /// Throws a [BindingError] when the mail is not open and no test faked
  /// the mail or the queues, a [StateError] for a template without a
  /// subject or a text, or
  /// a stored file nothing is uploaded at; what the template throws for
  /// data that makes an invalid email, such as a subject on two lines; and
  /// an [ArgumentError] when the attachments weigh more than
  /// [MailAttachment.maxTotalBytes] together, or those in the queue more
  /// than [MailAttachment.maxBytesInQueue].
  ///
  /// ```dart
  /// await Smtp.welcome.send(account, to: MailAddress(account.email));
  /// await Smtp.invoice.send(
  ///   order,
  ///   to: MailAddress(order.email),
  ///   bcc: [MailAddress('accounting@example.com')],
  /// );
  /// ```
  Future<void> send(
    T data, {
    required MailAddress to,
    List<MailAddress> cc = const [],
    List<MailAddress> bcc = const [],
    MailAddress? replyTo,
    MailLanguage? language,
  }) async {
    final rendered = render(
      data,
      to: to,
      cc: cc,
      bcc: bcc,
      replyTo: replyTo,
      language: language,
    );
    final attachments = [
      for (final attachment in _attachments) attachment(data),
    ];
    final email = attachments.isEmpty
        ? rendered
        : rendered.withAttachments(
            await MailAttachment.resolveAll(attachments),
          );
    final outbox = SmtpCapability.outbox;
    if (outbox != null) return outbox.record(this, data, email);
    await SmtpCapability.queue.push(email);
  }

  /// The email this template makes of its sample data, to look at it
  /// without sending it.
  ///
  /// A development route of the project shows it, so that the words and
  /// the look of an email are checked in a browser:
  ///
  /// ```dart
  /// final email = Smtp.welcome.preview();
  /// return Response(body: email.html ?? email.text, headers: {'content-type': 'text/html'});
  /// ```
  ///
  /// It is addressed to `preview@example.com`, written in [language] when this
  /// template has that translation, and does not seal this template. Throws a
  /// [StateError] when this template has no [SmtpClientBuilder.sample], no
  /// subject or no text.
  Email preview({MailLanguage? language}) {
    final sample =
        _sample ?? (throw StateError('The template $name has no sample.'));
    return _email(
      sample(),
      to: MailAddress('preview@example.com'),
      language: language,
    );
  }

  /// The email this template makes of [data], for [to], [cc] and [bcc].
  ///
  /// [send] calls it before it queues the email; it seals this template.
  /// Throws a [StateError] when this template has no subject or no text.
  @internal
  Email render(
    T data, {
    required MailAddress to,
    List<MailAddress> cc = const [],
    List<MailAddress> bcc = const [],
    MailAddress? replyTo,
    MailLanguage? language,
  }) {
    _seal.seal();
    return _email(
      data,
      to: to,
      cc: cc,
      bcc: bcc,
      replyTo: replyTo,
      language: language,
    );
  }

  /// The email made of [data] for [to], [cc] and [bcc], in the
  /// translation for [language] when there is one, in the default words
  /// otherwise.
  ///
  /// Throws a [StateError] when this template has no subject or no text.
  Email _email(
    T data, {
    required MailAddress to,
    List<MailAddress> cc = const [],
    List<MailAddress> bcc = const [],
    MailAddress? replyTo,
    MailLanguage? language,
  }) {
    final subject =
        _subject ??
        (throw StateError(
          'The template $name has no subject: give it one with '
          '..subject(...).',
        ));
    final text =
        _text ??
        (throw StateError(
          'The template $name has no text: give it one with ..text(...).',
        ));
    final translation = language == null ? null : _translations[language];
    return Email(
      to: [to],
      cc: cc,
      bcc: bcc,
      unsubscribe: _unsubscribe?.call(data),
      subject: (translation?.subject ?? subject)(data),
      text: (translation?.text ?? text)(data),
      html: translation == null
          ? _html?.call(data)
          : translation.html?.call(data),
      replyTo: replyTo,
      template: name,
      tag: _tag?.name,
      language: translation == null ? null : language,
    );
  }
}

/// The words of an email template, which its declaration writes by cascade
/// before the template sends its first email: the subject and the text,
/// both required, then an HTML version, translations, a tag, attachments,
/// an unsubscribe address and a sample.
///
/// What an email says belongs to its declaration, written once where the
/// template is named, not to the route that sends it: a route that changed
/// a subject would change it for every other sender, and only on its own
/// instance. The declaring function receives this builder and returns it as
/// the [SmtpClient] it is, so the member the generator writes, typed by
/// that return, sends and previews and offers none of the settings.
///
/// The generated code builds it with the name only. Each setting is given
/// once, except [attach], which adds a file each time, and a setting given
/// once the template has sent an email is refused.
///
/// ```dart
/// @smtp
/// SmtpClient<Account> welcome(SmtpClientBuilder<Account> m) => m
///   ..subject((account) => 'Welcome ${account.name}')
///   ..text((account) => 'Your account is ready.')
///   ..html((account) => '<p>Your account is ready.</p>')
///   ..tag(AppTag.onboarding);
/// ```
final class SmtpClientBuilder<T> extends SmtpClient<T> {
  /// The words of the template named [name], which the generated code
  /// passes.
  ///
  /// Throws an [ArgumentError] for a name that is not 3 to 63 lowercase
  /// letters, digits or dashes starting with a letter.
  SmtpClientBuilder(super.name) : super._();

  /// Computes the subject of every email of this template from its data,
  /// on one line.
  ///
  /// It is required: a send or a preview of a template without one throws
  /// a [StateError].
  ///
  /// ```dart
  /// m..subject((account) => 'Welcome ${account.name}');
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second subject, and a
  /// [StateError] once this template has sent an email.
  void subject(String Function(T data) subject) {
    _seal.check('subject', _subject);
    _subject = subject;
  }

  /// Computes the plain text of every email of this template from its
  /// data.
  ///
  /// It is required, even with an [html] version: a client that does not
  /// show HTML, and the filters that score a message, read it. A send or a
  /// preview of a template without one throws a [StateError].
  ///
  /// ```dart
  /// m..text((account) => 'Your account is ready.');
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second text, and a
  /// [StateError] once this template has sent an email.
  void text(String Function(T data) text) {
    _seal.check('text', _text);
    _text = text;
  }

  /// Adds an HTML version to every email of this template, computed from its
  /// data.
  ///
  /// The text stays: a client that does not show HTML, and the filters that
  /// score a message, read it.
  ///
  /// ```dart
  /// m
  ///   ..html((link) => '<a href="${htmlEscape.convert('$link')}">Reset</a>');
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second HTML, and a
  /// [StateError] once this template has sent an email.
  void html(String Function(T data) html) {
    _seal.check('html', _html);
    _html = html;
  }

  /// Sends every email of this template under [tag], which the callbacks
  /// carry and Amazon SES counts its deliveries, bounces and complaints by,
  /// read from the `X-SES-MESSAGE-TAGS` header.
  ///
  /// ```dart
  /// m..tag(AppTag.onboarding);
  /// ```
  ///
  /// Throws an [ArgumentError] for a tag whose name is not 1 to 256
  /// letters, digits, underscores or dashes, a [DuplicateDeclarationError]
  /// for a second tag, and a [StateError] once this template has sent an
  /// email.
  void tag(MailTag tag) {
    _seal.check('tag', _tag);
    checkTag(tag);
    _tag = tag;
  }

  /// Writes this template in [language] too: [subject], [text] and [html]
  /// replace the default ones for an email sent in that language.
  ///
  /// A send in a language without a translation falls back to the default
  /// words, and carries no `Content-Language`.
  ///
  /// ```dart
  /// m..translation(
  ///   MailLanguage.french,
  ///   subject: (account) => 'Bienvenue',
  ///   text: (account) => 'Votre compte est prêt.',
  ///   html: (account) => '<p>Votre compte est prêt.</p>',
  /// );
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second translation in
  /// [language], and a [StateError] once this template has sent an email.
  void translation(
    MailLanguage language, {
    required String Function(T data) subject,
    required String Function(T data) text,
    String Function(T data)? html,
  }) {
    _seal.check('translation in $language', _translations[language]);
    _translations[language] = _Translation(subject, text, html);
  }

  /// Attaches to every email of this template the file [attachment] builds
  /// from its data; a template attaches as many files as it calls this.
  ///
  /// ```dart
  /// m..attach((order) => MailAttachment(
  ///       invoicePdf(order),
  ///       filename: 'invoice-${order.number}.pdf',
  ///       contentType: 'application/pdf',
  ///     ));
  /// ```
  ///
  /// Throws a [StateError] once this template has sent an email.
  void attach(MailAttachment Function(T data) attachment) {
    _seal.check('attachment', null);
    _attachments.add(attachment);
  }

  /// Gives every email of this template the address [unsubscribe] computes
  /// from its data, where its recipient stops receiving them.
  ///
  /// It goes into the `List-Unsubscribe` header, with
  /// `List-Unsubscribe-Post: List-Unsubscribe=One-Click` for an `https`
  /// address (RFC 8058), which Gmail and Yahoo ask of a sender of bulk
  /// mail and show as an unsubscribe button. The project serves that
  /// address: a `POST` to it unsubscribes at once, without asking to
  /// confirm, and the address carries what identifies the recipient,
  /// signed, so that nobody else can unsubscribe them. A template of codes
  /// or receipts gives none.
  ///
  /// ```dart
  /// m..unsubscribe((account) => Uri.parse(
  ///   'https://app.example.com/unsubscribe?token=${account.unsubscribeToken}',
  /// ));
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second address, and a
  /// [StateError] once this template has sent an email. A send whose
  /// address is not `https` or `mailto`, or would break its header, throws
  /// an [ArgumentError].
  void unsubscribe(Uri Function(T data) unsubscribe) {
    _seal.check('unsubscribe', _unsubscribe);
    _unsubscribe = unsubscribe;
  }

  /// Gives this template [sample], the data of an example email that
  /// [preview] renders.
  ///
  /// ```dart
  /// m..sample(() => Uri.parse('https://app.example.com/reset#token=abc.def'));
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second sample, and a
  /// [StateError] once this template has sent an email.
  void sample(T Function() sample) {
    _seal.check('sample', _sample);
    _sample = sample;
  }
}

/// The words of a template in one language.
final class _Translation<T> {
  /// The [subject], [text] and [html] of the translation.
  const _Translation(this.subject, this.text, this.html);

  /// The subject, from the data.
  final String Function(T data) subject;

  /// The plain text, from the data.
  final String Function(T data) text;

  /// The HTML, from the data, or null for text only.
  final String Function(T data)? html;
}
