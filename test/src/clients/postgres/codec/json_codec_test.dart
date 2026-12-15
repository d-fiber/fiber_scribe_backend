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

import 'dart:convert';
import 'dart:typed_data';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:test/test.dart';

Object? _throughJson(Object? value) => jsonDecode(jsonEncode(value));

void main() {
  test('reads back every value it writes, through JSON', () {
    expect(pgDecodeFloat(_throughJson(pgEncodeFloat(0.25))), 0.25);
    expect(
      pgDecodeFloat(_throughJson(pgEncodeFloat(double.nan))).isNaN,
      isTrue,
    );
    expect(
      pgDecodeFloat(_throughJson(pgEncodeFloat(double.negativeInfinity))),
      double.negativeInfinity,
    );
    final at = DateTime.utc(2026, 10, 1, 9, 30, 15, 123);
    expect(pgDecodeTimestamptz(pgEncodeTimestamptz(at)), at);
    expect(pgDecodeTimestamp(pgEncodeTimestamp(at)), at);
    expect(pgDecodeDate(pgEncodeDate(at)), DateTime.utc(2026, 10));
    const clock = Duration(hours: 10, minutes: 30, microseconds: 500);
    expect(pgDecodeTime(pgEncodeTime(clock)), clock);
    expect(pgDecodeTime(pgEncodeTime(clock, withTimeZone: true)), clock);
    for (final wait in const [
      Duration(minutes: 3),
      Duration(days: 2, hours: 1, milliseconds: 5),
      Duration(seconds: -90),
    ]) {
      expect(pgDecodeInterval(pgEncodeInterval(wait)), wait, reason: '$wait');
    }
    final bytes = Uint8List.fromList([0, 15, 255]);
    expect(pgDecodeBytea(pgEncodeBytea(bytes)), bytes);
  });

  test('reads the forms Postgres writes', () {
    expect(
      pgDecodeInterval('1 day 02:00:03.5'),
      const Duration(days: 1, hours: 2, seconds: 3, milliseconds: 500),
    );
    expect(pgDecodeInterval('-2 days'), const Duration(days: -2));
    expect(pgDecodeInterval('-00:01:30'), const Duration(seconds: -90));
    expect(
      pgDecodeTime('10:30:00.5+02'),
      const Duration(hours: 8, minutes: 30, milliseconds: 500),
    );
    expect(pgDecodeDate('2026-10-01'), DateTime.utc(2026, 10));
  });

  test('refuses an interval in months, and any text it cannot read whole', () {
    for (final text in [
      '3 mons',
      '1 year 2 days',
      '2 fortnights',
      'soon',
      '5',
    ]) {
      expect(() => pgDecodeInterval(text), throwsFormatException, reason: text);
    }
  });
}
