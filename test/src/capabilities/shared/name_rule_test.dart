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

import 'package:fiber_scribe_backend/src/capabilities/shared/name_rule.dart';
import 'package:test/test.dart';

void main() {
  const rule = NameRule(min: 3, max: 6);

  test('accepts lowercase letters, digits and dashes within the lengths', () {
    for (final name in ['abc', 'a-1', 'abcdef', 'x9-y']) {
      expect(rule.check(name), name, reason: name);
    }
  });

  test('refuses a name too short, too long, or of another shape', () {
    for (final name in ['ab', 'abcdefg', '1abc', '-abc', 'Abc', 'a_b', 'a.b']) {
      expect(() => rule.check(name), throwsArgumentError, reason: name);
      expect(rule.accepts(name), isFalse, reason: name);
    }
  });

  test('names the rule in the message of its refusal', () {
    expect(
      () => rule.check('A'),
      throwsA(
        isA<ArgumentError>().having(
          (error) => error.message,
          'message',
          'must be 3 to 6 lowercase letters, digits or dashes, starting with a '
              'letter',
        ),
      ),
    );
  });
}
