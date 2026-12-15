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

import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

final List<int> _randomBits = [
  for (var bit = 52; bit < 64; bit++) bit,
  for (var bit = 66; bit < 128; bit++) bit,
];

void main() {
  group('Identifier', () {
    tearDown(Clock.reset);

    test('writes a lower-case UUID version 7 stamped with the clock', () {
      final at = DateTime.utc(2026, 10, 9, 14, 25, 3, 412);
      Clock.use(() => at);

      final id = Identifier.next();

      expect(Identifier.isValid(id), isTrue, reason: id);
      expect(Identifier.timeOf(id), at);
      expect(id.substring(0, 13), '01a1210d-9fb4');
    });

    test('never repeats, across many refills of its random bytes', () {
      final ids = {
        for (var index = 0; index < 50000; index++) Identifier.next(),
      };

      expect(ids, hasLength(50000));
      expect(ids.every(Identifier.isValid), isTrue);
    });

    test('draws each of its 74 random bits both ways', () {
      final seen = {for (final bit in _randomBits) bit: <bool>{}};
      for (var index = 0; index < 2000; index++) {
        final value = BigInt.parse(
          Identifier.next().replaceAll('-', ''),
          radix: 16,
        );
        for (final bit in _randomBits) {
          seen[bit]!.add((value >> (127 - bit)).isOdd);
        }
      }

      expect(
        [
          for (final MapEntry(key: bit, value: values) in seen.entries)
            if (values.length < 2) bit,
        ],
        isEmpty,
        reason: 'these bits never changed',
      );
    });

    test('refuses a value that is not a version 7 identifier', () {
      expect(
        Identifier.isValid('0199A3B2-7C1E-7D4F-9A2B-3C4D5E6F7A8B'),
        isFalse,
      );
      expect(
        Identifier.isValid('0199a3b2-7c1e-4d4f-9a2b-3c4d5e6f7a8b'),
        isFalse,
      );
      expect(
        Identifier.isValid('0199a3b2-7c1e-7d4f-7a2b-3c4d5e6f7a8b'),
        isFalse,
      );
      expect(() => Identifier.timeOf('nope'), throwsFormatException);
    });
  });
}
