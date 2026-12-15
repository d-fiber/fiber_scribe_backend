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
import 'package:test/test.dart';

void main() {
  test('reads a bare address and a named one', () {
    expect(MailAddress.parse(' ada@example.com ').email, 'ada@example.com');
    final named = MailAddress.parse('Ada Lovelace <ada@example.com>');
    expect(
      (named.name, named.email, named.domain),
      ('Ada Lovelace', 'ada@example.com', 'example.com'),
    );
    expect('$named', 'Ada Lovelace <ada@example.com>');
  });

  test('takes every character RFC 5322 allows unquoted in a local part', () {
    for (final email in [
      "o'brien@example.com",
      r"a.b!c#d$e%f&g'h*i+j/k=l?m^n_o`p{q|r}s~t-u@example.com",
    ]) {
      expect(MailAddress(email).email, email);
    }
  });

  test('refuses an address outside ASCII, which needs SMTPUTF8', () {
    for (final email in ['ada@exämple.com', 'adä@example.com']) {
      expect(() => MailAddress(email), throwsArgumentError, reason: email);
    }
  });

  test('refuses what could add a header or a recipient', () {
    for (final text in [
      'ada@example.com\r\nBcc: eve@evil.test',
      'ada@example.com>, eve@evil.test',
      'not an address',
      'ada@',
      '@example.com',
      'Ada "Q" <ada@example.com>',
    ]) {
      expect(() => MailAddress.parse(text), throwsArgumentError, reason: text);
      expect(MailAddress.tryParse(text), isNull, reason: text);
    }
  });
}
