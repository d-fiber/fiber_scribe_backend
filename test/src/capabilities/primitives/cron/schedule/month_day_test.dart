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
import 'package:scribe/src/capabilities/primitives/cron/schedule/calendar/calendar_month.dart';
import 'package:test/test.dart';

void main() {
  final november2026 = CalendarMonth(2026, 11);
  final february2026 = CalendarMonth(2026, 2);

  List<int> days(MonthDay choice, CalendarMonth month) => [
    for (var day = 1; day <= 31; day++)
      if (choice.daysIn(month).contains(day)) day,
  ];

  test('reads the shape of a month', () {
    expect(november2026.length, 30);
    expect(november2026.firstWeekday, CalendarMonth.sunday);
    expect(february2026.length, 28);
  });

  test('fires on a fixed day only in the months that have it', () {
    expect(days(const MonthDay.on(15), february2026), [15]);
    expect(days(const MonthDay.on(30), february2026), isEmpty);
  });

  test('counts back from the last day', () {
    expect(days(MonthDay.last, november2026), [30]);
    expect(days(MonthDay.last, CalendarMonth(2028, 2)), [29]);
    expect(days(const MonthDay.beforeLast(2), february2026), [26]);
    expect(days(const MonthDay.beforeLast(30), february2026), isEmpty);
  });

  test('moves a weekend day to the nearest business day of the month', () {
    expect(days(const MonthDay.nearestBusinessDay(15), november2026), [16]);
    expect(days(const MonthDay.nearestBusinessDay(14), november2026), [13]);
    expect(
      days(const MonthDay.nearestBusinessDay(1), CalendarMonth(2026, 8)),
      [3],
    );
    expect(
      days(const MonthDay.nearestBusinessDay(31), CalendarMonth(2026, 5)),
      [29],
    );
    expect(days(const MonthDay.nearestBusinessDay(30), february2026), isEmpty);
  });

  test('finds the last business day', () {
    expect(days(MonthDay.lastBusinessDay, CalendarMonth(2026, 5)), [29]);
    expect(days(MonthDay.lastBusinessDay, november2026), [30]);
  });

  test('finds the last and the nth of a weekday', () {
    expect(days(const MonthDay.lastOf(Weekday.friday), november2026), [27]);
    expect(days(const MonthDay.nth(2, Weekday.friday), november2026), [13]);
    expect(days(const MonthDay.nth(5, Weekday.monday), november2026), [30]);
    expect(days(const MonthDay.nth(5, Weekday.friday), november2026), isEmpty);
  });

  test('refuses numbers outside their bounds, even built at run time', () {
    final day = int.parse('32');
    expect(() => MonthDay.on(day), throwsA(isA<AssertionError>()));
  });
}
