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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

void main() {
  final ada = MailAddress('ada@example.com');

  SmtpClientBuilder<String> welcome() => SmtpClientBuilder<String>('welcome')
    ..subject((name) => 'Welcome $name')
    ..text((name) => 'Hello $name');

  test('renders its subject, text and HTML from the data', () {
    final template = welcome()..html((name) => '<p>Hello $name</p>');
    final email = template.render('Ada', to: ada);
    expect(
      (email.subject, email.text, email.html, email.to.single),
      ('Welcome Ada', 'Hello Ada', '<p>Hello Ada</p>', ada),
    );
    expect(welcome().render('Ada', to: ada).html, isNull);
  });

  test('refuses to render without a subject or a text', () {
    expect(
      () => SmtpClientBuilder<String>('untitled')
        ..text((name) => 'Hello')
        ..render('Ada', to: ada),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('..subject(...)'),
        ),
      ),
    );
    expect(
      () => SmtpClientBuilder<String>('empty')
        ..subject((name) => 'Hello')
        ..render('Ada', to: ada),
      throwsStateError,
    );
  });

  test('renders the copies, blind copies and unsubscribe address', () {
    final grace = MailAddress('grace@example.com');
    final auditor = MailAddress('auditor@example.com');
    final template = welcome()
      ..unsubscribe(
        (name) => Uri.parse('https://app.example.com/unsubscribe?name=$name'),
      );

    final email = template.render('Ada', to: ada, cc: [grace], bcc: [auditor]);

    expect(email.to, [ada]);
    expect(email.cc, [grace]);
    expect(email.bcc, [auditor]);
    expect(
      email.unsubscribe,
      Uri.parse('https://app.example.com/unsubscribe?name=Ada'),
    );
    expect(welcome().render('Ada', to: ada).unsubscribe, isNull);
  });

  test('refuses a second unsubscribe address', () {
    expect(
      () => welcome()
        ..unsubscribe((name) => Uri.parse('https://a.example/u'))
        ..unsubscribe((name) => Uri.parse('https://a.example/v')),
      throwsA(isA<DuplicateDeclarationError>()),
    );
  });

  test('refuses a second subject', () {
    expect(
      () => welcome()..subject((name) => 'Again'),
      throwsA(isA<DuplicateDeclarationError>()),
    );
  });

  test('refuses a second HTML, or one written after a send', () {
    expect(
      () => welcome()
        ..html((name) => '')
        ..html((name) => ''),
      throwsA(isA<DuplicateDeclarationError>()),
    );
    final used = welcome()..render('Ada', to: ada);
    expect(() => used.html((name) => ''), throwsStateError);
  });

  test('previews its sample without sealing itself', () {
    final template = welcome()
      ..html((name) => '<p>Hello $name</p>')
      ..sample(() => 'Ada');
    final preview = template.preview();
    expect(
      (preview.subject, preview.html, preview.to.single.email),
      ('Welcome Ada', '<p>Hello Ada</p>', 'preview@example.com'),
    );
    expect(() => welcome().preview(), throwsStateError);
    expect(
      () => template.sample(() => 'Bob'),
      throwsA(isA<DuplicateDeclarationError>()),
    );
  });

  test('carries its name and tag into each email', () {
    const tag = _Tag.onboarding;
    final template = welcome()..tag(tag);
    final email = template.render('Ada', to: ada);
    expect((email.template, email.tag), ('welcome', 'onboarding'));
    expect(
      () => welcome()..tag(_BadTag.on$boarding),
      throwsArgumentError,
    );
    expect(
      () => welcome()
        ..tag(tag)
        ..tag(tag),
      throwsA(isA<DuplicateDeclarationError>()),
    );
  });

  test(
    'writes in the language of the send, or falls back to its default words',
    () {
      const french = MailLanguage.french;
      final template = welcome()
        ..html((name) => '<p>Hello $name</p>')
        ..translation(
          french,
          subject: (name) => 'Bienvenue $name',
          text: (name) => 'Bonjour $name',
        );
      final translated = template.render('Ada', to: ada, language: french);
      expect(
        (
          translated.subject,
          translated.text,
          translated.html,
          translated.language,
        ),
        ('Bienvenue Ada', 'Bonjour Ada', null, french),
      );
      final fallback = template.render(
        'Ada',
        to: ada,
        language: MailLanguage.german,
      );
      expect(
        (fallback.subject, fallback.html, fallback.language),
        ('Welcome Ada', '<p>Hello Ada</p>', null),
      );
      expect(
        () => welcome()
          ..translation(french, subject: (_) => 's', text: (_) => 't')
          ..translation(french, subject: (_) => 's', text: (_) => 't'),
        throwsA(isA<DuplicateDeclarationError>()),
      );
    },
  );

  test('refuses a name its tags and tests could not carry', () {
    for (final name in ['', 'ab', 'Welcome', 'welcome email', '1-welcome']) {
      expect(
        () => SmtpClientBuilder<String>(name)
          ..subject((_) => 's')
          ..text((_) => 't'),
        throwsArgumentError,
        reason: name,
      );
    }
  });
}

enum _Tag implements MailTag { onboarding }

enum _BadTag implements MailTag { on$boarding }
