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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

void main() {
  final ada = MailAddress('ada@example.com', name: 'Ada');

  void openMail() => SmtpCapability.openWith(
    MemoryMailer(),
    from: MailAddress('no-reply@fiber.dev'),
  );

  tearDown(SmtpCapability.reset);

  test('travels through the queue unchanged', () {
    openMail();
    final email = Email(
      to: [ada],
      subject: 'Hello',
      text: 'Hi',
      html: '<p>Hi</p>',
      replyTo: MailAddress('help@example.com'),
      template: 'welcome',
      tag: 'onboarding',
      language: MailLanguage.french,
      cc: [MailAddress('grace@example.com')],
      bcc: [MailAddress('auditor@example.com')],
      unsubscribe: Uri.parse('https://app.example.com/u?t=abc'),
    );
    final back = Email.fromJson(email.toJson());
    expect(back.cc, email.cc);
    expect(back.bcc, email.bcc);
    expect(back.unsubscribe, email.unsubscribe);
    expect(back.language, MailLanguage.french);
    expect(back.id, email.id);
    expect((back.template, back.tag), ('welcome', 'onboarding'));
    expect(back.to, email.to);
    expect(
      (back.subject, back.text, back.html, back.replyTo, back.from),
      ('Hello', 'Hi', '<p>Hi</p>', email.replyTo, null),
    );
  });

  test('writes its JSON sealed, with nothing of it in clear', () {
    openMail();
    final json = Email(
      to: [ada],
      subject: 'Your code 482913',
      text: 'Type 482913',
      template: 'sign-in-code',
    ).toJson();

    expect(json.keys, ['sealed']);
    for (final clear in ['482913', 'ada@example.com', 'sign-in-code']) {
      expect(jsonEncode(json), isNot(contains(clear)), reason: clear);
    }
  });

  test('refuses a JSON written in clear or altered', () {
    openMail();
    final email = Email(to: [ada], subject: 'Hello', text: 'Hi');
    final sealed = email.toJson()['sealed']! as String;
    final at = sealed.indexOf('.') + 5;

    expect(
      () => Email.fromJson({
        'id': email.id,
        'to': const ['eve@example.com'],
        'subject': 'Hello',
        'text': 'Hi',
      }),
      throwsFormatException,
    );
    expect(
      () => Email.fromJson({
        'sealed': sealed.replaceRange(
          at,
          at + 1,
          sealed[at] == 'A' ? 'B' : 'A',
        ),
      }),
      throwsFormatException,
    );
  });

  test('counts copies and blind copies among its 50 recipients', () {
    expect(
      () => Email(
        to: List.filled(20, ada),
        cc: List.filled(20, ada),
        bcc: List.filled(11, ada),
        subject: 'Hello',
        text: 'x',
      ),
      throwsArgumentError,
    );
    expect(
      Email(
        to: const [],
        bcc: [ada],
        subject: 'Hello',
        text: 'x',
      ).recipients,
      [ada],
    );
  });

  test('refuses an unsubscribe address that is not https or mailto, or '
      'would break its header', () {
    for (final address in [
      'http://app.example.com/u',
      'javascript:alert(1)',
      'https:///u',
      'mailto:',
      'https://app.example.com/${'u' * 900}',
    ]) {
      expect(
        () => Email(
          to: [ada],
          subject: 'Hello',
          text: 'x',
          unsubscribe: Uri.parse(address),
        ),
        throwsArgumentError,
        reason: address,
      );
    }
    expect(
      () => Email(
        to: [ada],
        subject: 'Hello',
        text: 'x',
        unsubscribe: Uri(scheme: 'https', host: 'a.example', path: '/x>y'),
      ),
      returnsNormally,
      reason: 'a > in the path is percent-encoded, so it cannot close <...>',
    );
  });

  test('cannot be written for the queue before the mail is open', () {
    expect(
      () => Email(to: [ada], subject: 'Hello', text: 'Hi').toJson(),
      throwsA(isA<BindingError>()),
    );
  });

  test(
    'refuses a subject on two lines, no recipient, too many, or no text',
    () {
      expect(
        () => Email(to: [ada], subject: 'Hello\r\nBcc: eve@evil.test', text: 'x'),
        throwsArgumentError,
      );
      expect(
        () => Email(to: const [], subject: 'Hello', text: 'x'),
        throwsArgumentError,
      );
      expect(
        () => Email(to: List.filled(51, ada), subject: 'Hello', text: 'x'),
        throwsArgumentError,
      );
      expect(
        () => Email(to: [ada], subject: 'Hello', text: ''),
        throwsArgumentError,
      );
    },
  );

  test('refuses an identifier that is not a UUID version 7', () {
    for (final id in [
      'x@evil.example>\r\nBcc: eve@example.com\r\nX-Id: <x',
      '',
      '0190a1b2-c3d4-4e5f-8a9b-0c1d2e3f4a5b',
    ]) {
      expect(
        () => Email(to: [ada], subject: 'Hello', text: 'Hi', id: id),
        throwsArgumentError,
        reason: id,
      );
    }
    expect(
      Email(to: [ada], subject: 'Hello', text: 'Hi', id: Identifier.next()).id,
      isNotEmpty,
    );
  });

  test('refuses a tag that would break the header it goes into', () {
    expect(
      () => Email(
        to: [ada],
        subject: 'Hello',
        text: 'x',
        tag: 'onboarding\r\nBcc: eve@evil.test',
      ),
      throwsArgumentError,
    );
    expect(
      Email(to: [ada], subject: 'Hello', text: 'x', tag: 'onboarding').tag,
      'onboarding',
    );
  });
}
