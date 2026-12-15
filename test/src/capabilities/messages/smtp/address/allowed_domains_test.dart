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
  final allow = AllowedDomains(const ['Example.com', 'fiber.dev']);

  test('allows the domains given and their subdomains, in any case', () {
    expect(allow.allows(MailAddress('ada@example.com')), isTrue);
    expect(allow.allows(MailAddress('ada@EXAMPLE.com')), isTrue);
    expect(allow.allows(MailAddress('ada@team.fiber.dev')), isTrue);
  });

  test('holds back any other domain, a lookalike included', () {
    expect(allow.allows(MailAddress('ada@gmail.com')), isFalse);
    expect(allow.allows(MailAddress('ada@notfiber.dev')), isFalse);
    expect(allow.allows(MailAddress('ada@fiber.dev.evil.com')), isFalse);
  });

  test('reads MAIL_ALLOW, and refuses what is not a list of domains', () {
    expect(AllowedDomains.parse(' example.com , fiber.dev ').domains, {
      'example.com',
      'fiber.dev',
    });
    for (final text in ['', 'example', 'example.com,,', 'ada@example.com']) {
      expect(
        () => AllowedDomains.parse(text),
        throwsA(isA<ConfigurationError>()),
        reason: text,
      );
    }
  });
}
