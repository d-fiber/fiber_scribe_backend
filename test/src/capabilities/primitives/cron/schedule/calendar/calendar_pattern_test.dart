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

import 'package:scribe/capabilities.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/calendar/bit_set.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/calendar/calendar_pattern.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/calendar/weekday_set.dart';
import 'package:test/test.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  final paris = TimeZone.europeParis.location;

  CalendarPattern at(int hour, int minute, {MonthDay? on}) => CalendarPattern(
    minutes: BitSet.of(minute),
    hours: BitSet.of(hour),
    days: on?.daysIn,
  );

  test(
    'fires at the next matching minute, strictly after the given instant',
    () {
      final at3 = DateTime.utc(2026, 10, 1, 3);
      expect(at(3, 0).next(DateTime.utc(2026, 10, 1, 2, 59, 59), tz.UTC), at3);
      expect(at(3, 0).next(at3, tz.UTC), DateTime.utc(2026, 10, 2, 3));
    },
  );

  test('reads several hours and minutes', () {
    final quarters = CalendarPattern(
      minutes: BitSet.range(0, 59, step: 15),
      hours: BitSet.range(9, 18),
    );
    expect(
      quarters.next(DateTime.utc(2026, 10, 1, 18, 46), tz.UTC),
      DateTime.utc(2026, 10, 2, 9),
    );
    expect(
      quarters.next(DateTime.utc(2026, 10, 1, 10, 31), tz.UTC),
      DateTime.utc(2026, 10, 1, 10, 45),
    );
  });

  test('fires only on the days selected, skipping the months without one', () {
    expect(
      at(0, 0, on: const MonthDay.on(31)).next(DateTime.utc(2026, 4), tz.UTC),
      DateTime.utc(2026, 5, 31),
    );
    expect(
      at(
        0,
        0,
        on: const MonthDay.nth(5, Weekday.monday),
      ).next(DateTime.utc(2026, 10), tz.UTC),
      DateTime.utc(2026, 11, 30),
    );
    final weekends = CalendarPattern(
      minutes: BitSet.of(0),
      hours: BitSet.of(10),
      days: WeekdaySet(const [Weekday.saturday, Weekday.sunday]).daysIn,
    );
    expect(
      weekends.next(DateTime.utc(2026, 10, 5), tz.UTC),
      DateTime.utc(2026, 10, 10, 10),
    );
  });

  test('reads the clocks of its zone, summer time included', () {
    expect(
      at(8, 0).next(DateTime.utc(2026, 7), paris),
      DateTime.utc(2026, 7, 1, 6),
    );
    expect(
      at(8, 0).next(DateTime.utc(2026, 12), paris),
      DateTime.utc(2026, 12, 1, 7),
    );
  });

  test('skips a local time the change to summer time removes', () {
    expect(
      at(2, 30).next(DateTime.utc(2026, 3, 28, 12), paris),
      DateTime.utc(2026, 3, 30, 0, 30),
    );
  });

  test('fires once at a local time the change back repeats', () {
    final first = at(2, 30).next(DateTime.utc(2026, 10, 24, 12), paris);
    expect(first.day, 25);
    expect(at(2, 30).next(first, paris), DateTime.utc(2026, 10, 26, 1, 30));
  });

  test('gives up on a pattern that never fires', () {
    final never = CalendarPattern(
      minutes: BitSet.of(0),
      hours: BitSet.of(0),
      days: (_) => BitSet.empty,
    );
    expect(() => never.next(DateTime.utc(2026), tz.UTC), throwsStateError);
  });
}
