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

import 'package:fiber_scribe_backend/src/capabilities/storage/cache/stampede/early_refresh.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 10);

  bool due(
    Duration untilExpiry,
    Duration cost, {
    double beta = 1,
    double draw = 0.5,
  }) => refreshesEarly(
    now: now,
    expiresAt: now.add(untilExpiry),
    cost: cost,
    beta: beta,
    draw: draw,
  );

  group('refreshesEarly', () {
    test('never refreshes a value that cost nothing, or with beta zero', () {
      expect(
        due(Duration.zero + const Duration(milliseconds: 1), Duration.zero),
        isFalse,
      );
      expect(
        due(
          const Duration(milliseconds: 1),
          const Duration(seconds: 1),
          beta: 0,
        ),
        isFalse,
      );
    });

    test('refreshes earlier as the computation costs more', () {
      const untilExpiry = Duration(milliseconds: 500);
      expect(due(untilExpiry, const Duration(milliseconds: 10)), isFalse);
      expect(due(untilExpiry, const Duration(seconds: 2)), isTrue);
    });

    test('refreshes earlier as the expiry nears', () {
      const cost = Duration(milliseconds: 100);
      expect(due(const Duration(minutes: 1), cost), isFalse);
      expect(due(const Duration(milliseconds: 10), cost), isTrue);
    });
  });
}
