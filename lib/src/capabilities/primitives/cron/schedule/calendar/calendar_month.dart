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

import 'package:meta/meta.dart';

/// A month of the calendar, as the days of a schedule read it: how many days
/// it has, and on which weekday it starts.
///
/// Choices such as `MonthDay.last`, `MonthDay.nearestBusinessDay` or
/// `MonthDay.nth` depend on the shape of the month they are read in.
/// Computing that shape once per month visited, rather than in each choice,
/// keeps the choices short and the search fast.
///
/// It holds the length of the month and the weekday of its first day, with
/// the few questions the choices ask about them. Weekdays are numbered as
/// cron numbers them, 0 for Sunday to 6 for Saturday, not as
/// [DateTime.weekday] does.
///
/// The search builds one per month it visits, and the choices ask it.
///
/// ```dart
/// final november = CalendarMonth(2026, 11); // starts on a Sunday, 30 days
/// november.firstDayOn(5);                   // 6, its first Friday
/// november.lastDayOn(5);                    // 27, its last Friday
/// november.weekdayOf(15);                   // 0, a Sunday
/// ```
@immutable
final class CalendarMonth {
  /// The [month]th month of [year], [month] from 1 to 12.
  CalendarMonth(int year, int month)
    : length = DateTime.utc(year, month + 1, 0).day,
      firstWeekday = DateTime.utc(year, month).weekday % 7;

  /// The number cron gives Sunday, 0, which [DateTime.sunday], 7, is not.
  static const int sunday = 0;

  /// The number cron gives Saturday, 6.
  static const int saturday = 6;

  /// The number of days of this month, 28 to 31, leap years counted.
  final int length;

  /// The weekday of the 1st of this month, 0 for Sunday to 6 for Saturday.
  final int firstWeekday;

  /// The weekday of [day] in this month, 0 for Sunday to 6 for Saturday.
  ///
  /// ```dart
  /// CalendarMonth(2026, 11).weekdayOf(14); // 6, a Saturday
  /// ```
  int weekdayOf(int day) => (firstWeekday + day - 1) % 7;

  /// The first day of this month that falls on [weekday], 0 being Sunday.
  ///
  /// It is where `MonthDay.nth(2, Weekday.friday)` starts counting: the first
  /// Friday, then a week later.
  int firstDayOn(int weekday) => 1 + (weekday - firstWeekday + 7) % 7;

  /// The last day of this month that falls on [weekday], 0 being Sunday, which
  /// `MonthDay.lastOf(Weekday.friday)` names for the last Friday.
  int lastDayOn(int weekday) {
    final first = firstDayOn(weekday);
    return first + (length - first) ~/ 7 * 7;
  }
}
