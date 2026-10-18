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
import 'package:scribe/src/capabilities/primitives/cron/schedule/calendar/day_selection.dart';
import 'package:timezone/timezone.dart' as tz;

/// The instants a calendar schedule fires at: the minutes and hours of the
/// day it allows, on the days it selects.
///
/// `Schedule.daily`, `weekly` and `monthly` all fire at times of day on some
/// days, read on the clocks of a zone. One pattern computes the next instant
/// for all of them, summer time included, so the computation is written and
/// tested once.
///
/// It holds the minutes and hours allowed as [BitSet]s, and the days as a
/// [DaySelection], or every day when it is null. [next] finds the next
/// instant in a few jumps rather than one step per minute.
///
/// A schedule builds its patterns from typed values, and asks them for
/// instants.
///
/// ```dart
/// final pattern = CalendarPattern(
///   minutes: BitSet.of(0),
///   hours: BitSet.of(9),
///   days: WeekdaySet(Weekday.workdays).daysIn,
/// );
/// pattern.next(DateTime.utc(2026, 10, 3), tz.UTC); // Monday 5 October 2026, 09:00 UTC
/// ```
@immutable
final class CalendarPattern {
  /// The pattern of [minutes] past [hours], on [days] or every day.
  const CalendarPattern({
    required this.minutes,
    required this.hours,
    this.days,
  });

  /// The minutes of the hour allowed, 0 to 59.
  final BitSet minutes;

  /// The hours of the day allowed, 0 to 23.
  final BitSet hours;

  /// The days allowed, or null for every day.
  final DaySelection? days;

  /// How many years [next] looks ahead before giving up.
  ///
  /// The rarest day a schedule can name, the 31st or the fifth of a
  /// weekday, comes back within a few months; the horizon only guards
  /// against a pattern that never fires.
  static const int horizonYears = 30;

  /// The first instant strictly after [after] that this pattern names,
  /// read on the clocks of [location], in UTC.
  ///
  /// A local time skipped by the change to summer time does not happen
  /// that day, and a local time repeated by the change back happens once.
  ///
  /// ```dart
  /// final paris = TimeZone.europeParis.location;
  /// CalendarPattern(minutes: BitSet.of(0), hours: BitSet.of(8))
  ///     .next(DateTime.utc(2026, 7), paris); // 2026-07-01 06:00 UTC
  /// ```
  ///
  /// Throws a [StateError] when there is no occurrence within
  /// [horizonYears].
  DateTime next(DateTime after, tz.Location location) {
    final local = tz.TZDateTime.from(after, location);
    var wall = DateTime.utc(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute + 1,
    );
    final limit = local.year + horizonYears;
    var daysOf = -1;
    var allowed = BitSet.empty;
    while (wall.year < limit) {
      final selection = days;
      if (selection != null) {
        final key = wall.year * 12 + wall.month;
        if (key != daysOf) {
          daysOf = key;
          allowed = selection(CalendarMonth(wall.year, wall.month));
        }
        final day = allowed.firstFrom(wall.day);
        if (day != wall.day) {
          wall = day == null
              ? DateTime.utc(wall.year, wall.month + 1)
              : DateTime.utc(wall.year, wall.month, day);
          continue;
        }
      }
      final hour = hours.firstFrom(wall.hour);
      if (hour != wall.hour) {
        wall = hour == null
            ? DateTime.utc(wall.year, wall.month, wall.day + 1)
            : DateTime.utc(wall.year, wall.month, wall.day, hour);
        continue;
      }
      final minute = minutes.firstFrom(wall.minute);
      if (minute != wall.minute) {
        wall = minute == null
            ? DateTime.utc(wall.year, wall.month, wall.day, wall.hour + 1)
            : DateTime.utc(wall.year, wall.month, wall.day, wall.hour, minute);
        continue;
      }
      final instant = tz.TZDateTime(
        location,
        wall.year,
        wall.month,
        wall.day,
        wall.hour,
        wall.minute,
      );
      final exists = instant.hour == wall.hour && instant.minute == wall.minute;
      if (exists && instant.isAfter(after)) return instant.toUtc().native;
      wall = wall.add(const Duration(minutes: 1));
    }
    throw StateError('This pattern has no occurrence in $horizonYears years.');
  }
}
