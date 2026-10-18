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
import 'package:scribe/src/capabilities/primitives/cron/schedule/calendar/bit_set.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/calendar/calendar_month.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/weekday.dart';

/// Days of the week, as a weekly schedule fires on them.
///
/// `Schedule.weekly` names weekdays, and the search reads days of the month;
/// this selection turns the first into the second for each month.
///
/// It selects every day of the month that falls on one of its weekdays.
///
/// A weekly schedule gives its [daysIn] to its pattern.
///
/// ```dart
/// WeekdaySet(const [Weekday.sunday]).daysIn(CalendarMonth(2026, 11)); // {1, 8, 15, 22, 29}
/// ```
@immutable
final class WeekdaySet {
  /// The days [weekdays]; a weekday given twice counts once.
  WeekdaySet(List<Weekday> weekdays)
    : _weekdays = weekdays.fold(
        BitSet.empty,
        (set, weekday) => set | BitSet.of(weekday.number),
      );

  /// The weekdays, by their cron numbers, 0 for Sunday to 6 for Saturday.
  final BitSet _weekdays;

  /// Every day of [month] that falls on one of these weekdays; it is the
  /// `DaySelection` of a weekly schedule.
  BitSet daysIn(CalendarMonth month) {
    var days = BitSet.empty;
    for (var weekday = 0; weekday < 7; weekday++) {
      if (!_weekdays.contains(weekday)) continue;
      for (var day = month.firstDayOn(weekday); day <= month.length; day += 7) {
        days = days | BitSet.of(day);
      }
    }
    return days;
  }
}
