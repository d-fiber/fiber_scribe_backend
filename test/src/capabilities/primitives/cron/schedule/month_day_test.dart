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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:test/test.dart';

void main() {
  int? dayIn(MonthDay choice, int year, int month) {
    final start = DateTime.utc(year, month);
    final fired = Schedule.monthly(
      choice,
      at: TimeOfDay.midnight,
    ).next(start.subtract(const Duration(microseconds: 1)));
    return fired.month == month ? fired.day : null;
  }

  test('fires on a fixed day only in the months that have it', () {
    expect(dayIn(const MonthDay.on(15), 2026, 2), 15);
    expect(dayIn(const MonthDay.on(30), 2026, 2), isNull);
  });

  test('counts back from the last day', () {
    expect(dayIn(MonthDay.last, 2026, 11), 30);
    expect(dayIn(MonthDay.last, 2028, 2), 29);
    expect(dayIn(const MonthDay.beforeLast(2), 2026, 2), 26);
    expect(dayIn(const MonthDay.beforeLast(30), 2026, 2), isNull);
  });

  test('moves a weekend day to the nearest business day of the month', () {
    expect(dayIn(const MonthDay.nearestBusinessDay(15), 2026, 11), 16);
    expect(dayIn(const MonthDay.nearestBusinessDay(14), 2026, 11), 13);
    expect(dayIn(const MonthDay.nearestBusinessDay(1), 2026, 8), 3);
    expect(dayIn(const MonthDay.nearestBusinessDay(31), 2026, 5), 29);
    expect(dayIn(const MonthDay.nearestBusinessDay(30), 2026, 2), isNull);
  });

  test('finds the last business day', () {
    expect(dayIn(MonthDay.lastBusinessDay, 2026, 5), 29);
    expect(dayIn(MonthDay.lastBusinessDay, 2026, 11), 30);
  });

  test('finds the last and the nth of a weekday', () {
    expect(dayIn(const MonthDay.lastOf(Weekday.friday), 2026, 11), 27);
    expect(dayIn(const MonthDay.nth(2, Weekday.friday), 2026, 11), 13);
    expect(dayIn(const MonthDay.nth(5, Weekday.monday), 2026, 11), 30);
    expect(dayIn(const MonthDay.nth(5, Weekday.friday), 2026, 11), isNull);
  });

  test('refuses numbers outside their bounds, even built at run time', () {
    final day = int.parse('32');
    expect(() => MonthDay.on(day), throwsA(isA<AssertionError>()));
  });
}
