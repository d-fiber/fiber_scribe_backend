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

import 'package:fiber_scribe_backend/src/types/values/backoff.dart';
import 'package:test/test.dart';

void main() {
  test('doubles from the first wait up to the longest', () {
    const backoff = Backoff(Duration(seconds: 10), max: Duration(minutes: 5));

    expect(backoff.after(0), const Duration(seconds: 10));
    expect(backoff.after(1), const Duration(seconds: 10));
    expect(backoff.after(3), const Duration(seconds: 40));
    expect(backoff.after(9), const Duration(minutes: 5));
  });

  test('spreads a wait between its half and itself', () {
    const backoff = Backoff(Duration(seconds: 10), max: Duration(minutes: 5));

    for (var each = 0; each < 1000; each++) {
      expect(
        backoff.spreadAfter(3).inMilliseconds,
        inInclusiveRange(20000, 40000),
      );
    }
  });

  test('spreads a wait of a year without throwing', () {
    const year = Duration(days: 365);
    const backoff = Backoff(year, max: year);

    for (var each = 0; each < 1000; each++) {
      expect(
        backoff.spreadAfter(1).inMilliseconds,
        inInclusiveRange(year.inMilliseconds ~/ 2, year.inMilliseconds),
      );
    }
  });

  test('spreads a wait of zero to zero', () {
    expect(
      const Backoff(Duration.zero, max: Duration.zero).spreadAfter(4),
      Duration.zero,
    );
  });
}
