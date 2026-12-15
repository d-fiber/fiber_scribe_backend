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
  test('requires STARTTLS on smtp, and TLS from the start on smtps', () {
    final starttls = MailUrl.parse('smtp://user:p%40ss@smtp.example.com');
    expect(
      (starttls.security, starttls.port, starttls.username, starttls.password),
      (SmtpSecurity.startTls, 587, 'user', 'p@ss'),
    );
    final implicit = MailUrl.parse('smtps://smtp.example.com');
    expect((implicit.security, implicit.port), (SmtpSecurity.implicitTls, 465));
  });

  test('authenticates only when the address names a user', () {
    expect(
      MailUrl.parse('smtp://user@smtp.example.com').credentials,
      (user: 'user', password: null),
    );
    expect(
      MailUrl.parse('smtp://:secret@smtp.example.com').credentials,
      isNull,
    );
    expect(MailUrl.parse('smtp://smtp.example.com').credentials, isNull);
  });

  test('takes the default port of its security', () {
    expect(
      [for (final security in SmtpSecurity.values) security.defaultPort],
      [465, 587, 587],
    );
  });

  test('allows a plain connection to this machine only', () {
    expect(
      MailUrl.parse('smtp://127.0.0.1:1025?tls=none').security,
      SmtpSecurity.none,
    );
    expect(
      () => MailUrl.parse('smtp://smtp.example.com?tls=none'),
      throwsA(isA<ConfigurationError>()),
    );
  });

  test('allows a plain connection to a service of a compose file', () {
    for (final host in ['localhost', 'mailpit', '[::1]', '127.0.0.2']) {
      expect(
        MailUrl.parse('smtp://$host:1025?tls=none').security,
        SmtpSecurity.none,
        reason: host,
      );
    }
  });

  test('refuses a plain connection to an address of another machine', () {
    for (final host in [
      '[2001:4860:4860::8888]',
      '134744072',
      '0x08080808',
      '10.0.0.5',
    ]) {
      expect(
        () => MailUrl.parse('smtp://u:p@$host:25?tls=none'),
        throwsA(isA<ConfigurationError>()),
        reason: host,
      );
    }
  });

  test('refuses what it cannot use, without quoting the password', () {
    for (final raw in [
      'http://x',
      'ses://eu-west-3',
      'smtps://h?tls=none',
      'smtp://user:hunter2@',
    ]) {
      expect(
        () => MailUrl.parse(raw),
        throwsA(
          isA<ConfigurationError>().having(
            (e) => e.message,
            'message',
            isNot(contains('hunter2')),
          ),
        ),
        reason: raw,
      );
    }
  });
}
