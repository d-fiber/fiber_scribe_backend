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

Matcher _refusedOn(String field) => throwsA(
  isA<Refusal>()
      .having((refusal) => refusal.kind, 'kind', RefusalKind.invalid)
      .having((refusal) => refusal.field, 'field', field),
);

void main() {
  group('PageRequest.fromQuery', () {
    test('reads the offset and the size, with their defaults', () {
      final given = PageRequest.fromQuery(const {'offset': '40', 'size': '10'});
      final defaults = PageRequest.fromQuery(const {});

      expect((given.offset, given.size), (40, 10));
      expect((defaults.offset, defaults.size), (0, 20));
    });

    test('refuses a number it cannot read, naming the parameter', () {
      expect(
        () => PageRequest.fromQuery(const {'offset': 'x'}),
        _refusedOn('offset'),
      );
      expect(
        () => PageRequest.fromQuery(const {'size': '1.5'}),
        _refusedOn('size'),
      );
    });

    test('refuses a size outside 1 to the maximum', () {
      expect(
        () => PageRequest.fromQuery(const {'size': '0'}),
        _refusedOn('size'),
      );
      expect(
        () => PageRequest.fromQuery(const {'size': '11'}, maxSize: 10),
        _refusedOn('size'),
      );
    });
  });

  group('CursorRequest.fromQuery', () {
    test('reads the size and the cursor, with the default size', () {
      final given = CursorRequest.fromQuery(const {
        'size': '5',
        'after': 'abc',
      });
      final defaults = CursorRequest.fromQuery(const {});

      expect((given.size, given.after), (5, 'abc'));
      expect((defaults.size, defaults.after), (20, null));
    });

    test('refuses a size it cannot read or outside its bounds', () {
      expect(
        () => CursorRequest.fromQuery(const {'size': 'ten'}),
        _refusedOn('size'),
      );
      expect(
        () => CursorRequest.fromQuery(const {'size': '101'}),
        _refusedOn('size'),
      );
    });
  });
}
