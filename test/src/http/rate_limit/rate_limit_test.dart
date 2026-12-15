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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:test/test.dart';

RateLimit _limit({
  int limit = 10,
  Duration window = const Duration(minutes: 1),
  Duration penalty = const Duration(minutes: 1),
  Duration maxPenalty = const Duration(days: 1),
  Duration strikeMemory = const Duration(hours: 24),
}) => RateLimit(
  key: 'checked',
  limit: limit,
  window: window,
  penalty: penalty,
  maxPenalty: maxPenalty,
  strikeMemory: strikeMemory,
);

void main() {
  group('RateLimit.check', () {
    test('accepts a limit that can limit something', () {
      expect(_limit().check, returnsNormally);
      expect(_limit(strikeMemory: Duration.zero).check, returnsNormally);
    });

    test('refuses a window or a penalty under a millisecond', () {
      for (final short in [
        Duration.zero,
        const Duration(microseconds: 500),
        const Duration(milliseconds: -1),
      ]) {
        expect(_limit(window: short).check, throwsArgumentError);
        expect(_limit(penalty: short).check, throwsArgumentError);
      }
    });

    test('refuses a maximum penalty under the penalty', () {
      expect(
        _limit(maxPenalty: const Duration(seconds: 30)).check,
        throwsArgumentError,
      );
    });

    test('refuses a negative strike memory', () {
      expect(
        _limit(strikeMemory: const Duration(seconds: -1)).check,
        throwsArgumentError,
      );
    });
  });
}
