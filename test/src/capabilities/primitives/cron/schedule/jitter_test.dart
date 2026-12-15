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

import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/schedule/jitter.dart';
import 'package:test/test.dart';

void main() {
  final occurrence = DateTime.utc(2026, 10, 1, 10);
  final following = DateTime.utc(2026, 10, 1, 11);
  final jitter = Jitter(const Duration(minutes: 10));

  test('draws the same start for the same cron and occurrence', () {
    expect(
      jitter.startOf('report', occurrence, following),
      Jitter(
        const Duration(minutes: 10),
      ).startOf('report', occurrence, following),
    );
  });

  test('starts within its maximum, and apart for two crons', () {
    final starts = {
      for (final name in ['alpha', 'bravo', 'charlie', 'delta', 'echo']) jitter.startOf(name, occurrence, following),
    };
    expect(starts.length, greaterThan(1));
    for (final start in starts) {
      expect(
        start.difference(occurrence),
        allOf(
          greaterThanOrEqualTo(Duration.zero),
          lessThan(const Duration(minutes: 10)),
        ),
      );
    }
  });

  test('stays below the time to the next occurrence', () {
    final soon = occurrence.add(const Duration(minutes: 1));
    final start = Jitter(
      const Duration(hours: 1),
    ).startOf('busy', occurrence, soon);
    expect(start.isBefore(soon), isTrue);
  });

  test('refuses a maximum that is not positive', () {
    expect(() => Jitter(Duration.zero), throwsArgumentError);
  });
}
