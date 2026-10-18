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

import 'package:scribe/src/capabilities/primitives/cron/schedule/calendar/bit_set.dart';
import 'package:test/test.dart';

void main() {
  test('finds the lowest value at or above a start, or none', () {
    final set = BitSet.range(10, 50, step: 20);
    expect(set.firstFrom(0), 10);
    expect(set.firstFrom(10), 10);
    expect(set.firstFrom(11), 30);
    expect(set.firstFrom(51), isNull);
    expect(BitSet.empty.firstFrom(0), isNull);
  });

  test('holds values up to 59, the last minute', () {
    final minutes = BitSet.range(0, 59);
    expect(minutes.contains(59), isTrue);
    expect(minutes.firstFrom(59), 59);
    expect(minutes.contains(60), isFalse);
  });

  test('joins two sets', () {
    final set = BitSet.of(3) | BitSet.of(31);
    expect(set.contains(3), isTrue);
    expect(set.contains(31), isTrue);
    expect(set.contains(4), isFalse);
  });
}
