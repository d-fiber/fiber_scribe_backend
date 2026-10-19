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

import 'package:engine/kit.dart' show CronSchedule, ScheduleDays;
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/month_day.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/time_of_day.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/time_zone.g.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/weekday.dart';

/// When a cron fires: the instants of its occurrences.
///
/// Every instance of the fleet computes the same instants from the same
/// schedule, without talking to the others. That is what lets them agree on
/// an occurrence before any lock is taken; the lock then only decides which
/// of them runs it. A schedule therefore never depends on when an instance
/// started. It is written with typed values, never with a string: a time, a
/// weekday, a day of the month or a zone that does not exist fails to
/// compile, or at the latest when the cron is declared.
///
/// There is one factory per common way of saying when.
///
/// | Factory | Fires |
/// | --- | --- |
/// | [Schedule.every] | at a fixed period, on a grid from the Unix epoch |
/// | [Schedule.hourly] | at a minute of every hour |
/// | [Schedule.daily] | at times of every day |
/// | [Schedule.weekdays] | at a time, Monday to Friday |
/// | [Schedule.weekly] | at a time, on the weekdays given |
/// | [Schedule.monthly] | at a time, on a day of each month |
///
/// All but [Schedule.every] read the clocks of a [TimeZone], UTC unless
/// another is given, so that 08:00 stays 08:00 across the changes of summer
/// time. The class is sealed, with two cases, [Every] and [Calendar].
///
/// A cron takes one by `CronClient.schedule`.
///
/// ```dart
/// c..schedule(Schedule.every(const Duration(minutes: 30)));
/// c..schedule(Schedule.daily(const [TimeOfDay(8)], zone: TimeZone.europeParis));
/// c..schedule(Schedule.weekdays(const TimeOfDay(9)));
/// c..schedule(Schedule.monthly(const MonthDay.nearestBusinessDay(25), at: const TimeOfDay(6)));
/// ```
@immutable
sealed class Schedule {
  /// A schedule, built by one of the factories below.
  const Schedule();

  /// Every [period], on the grid that starts at the Unix epoch.
  ///
  /// Counted from the start of an instance, two instances started a few seconds apart would name two series of instants, and a
  /// cron of one minute would run once per instance. On the grid, every
  /// instance names 09:00, 09:30, 10:00 for a period of thirty minutes.
  ///
  /// Use it for housekeeping whose hour does not matter: cleaning expired
  /// tokens, refreshing a cache, polling a provider. It reads no zone: the
  /// grid is in UTC.
  ///
  /// ```dart
  /// Schedule.every(const Duration(minutes: 30)); // :00 and :30 of every hour, UTC
  /// Schedule.every(const Duration(hours: 6));    // 00:00, 06:00, 12:00, 18:00 UTC
  /// ```
  ///
  /// Throws an [ArgumentError] unless [period] is a whole number of
  /// minutes, at least one: the locks of a cron are taken per minute.
  factory Schedule.every(Duration period) = Every;

  /// At [minute] past every hour, on the clocks of [zone].
  ///
  /// The zone matters where the offset is not a whole number of hours:
  /// minute 0 in `Asia/Kolkata` is minute 30 in UTC.
  ///
  /// ```dart
  /// Schedule.hourly();            // :00 of every hour, UTC
  /// Schedule.hourly(minute: 15);  // :15 of every hour
  /// ```
  ///
  /// Throws an [ArgumentError] unless [minute] is 0 to 59.
  factory Schedule.hourly({int minute = 0, TimeZone zone = TimeZone.utc}) {
    if (minute < 0 || minute > 59) {
      throw ArgumentError.value(minute, 'minute', 'must be 0 to 59');
    }
    return Calendar._(zone, ScheduleDays.everyDay, [
      for (var hour = 0; hour < 24; hour++) (hour, minute),
    ]);
  }

  /// At each of [times], every day, on the clocks of [zone].
  ///
  /// Use it for work that belongs to a time of day for people: a digest at
  /// 08:00 local time, a report at 18:30. A time given twice fires once.
  ///
  /// ```dart
  /// Schedule.daily(const [TimeOfDay.midnight]);                                // 00:00 UTC
  /// Schedule.daily(const [TimeOfDay(8), TimeOfDay(20, 30)], zone: TimeZone.europeParis);
  /// ```
  ///
  /// Throws an [ArgumentError] for an empty list, or a time built at run
  /// time outside 00:00 to 23:59.
  factory Schedule.daily(
    List<TimeOfDay> times, {
    TimeZone zone = TimeZone.utc,
  }) {
    if (times.isEmpty) throw ArgumentError.value(times, 'times', 'is empty');
    return Calendar._(zone, ScheduleDays.everyDay, _timesOf(times));
  }

  /// At [at], Monday to Friday, on the clocks of [zone].
  ///
  /// ```dart
  /// Schedule.weekdays(const TimeOfDay(9), zone: TimeZone.europeParis);
  /// ```
  ///
  /// Throws an [ArgumentError] for a time built at run time outside 00:00
  /// to 23:59.
  factory Schedule.weekdays(TimeOfDay at, {TimeZone zone = TimeZone.utc}) =>
      Schedule.weekly(Weekday.workdays, at: at, zone: zone);

  /// At [at], on each of [days], on the clocks of [zone].
  ///
  /// ```dart
  /// Schedule.weekly(const [Weekday.monday], at: const TimeOfDay(7));
  /// Schedule.weekly(const [Weekday.saturday, Weekday.sunday], at: const TimeOfDay(10));
  /// ```
  ///
  /// Throws an [ArgumentError] for an empty list of days, or a time built
  /// at run time outside 00:00 to 23:59.
  factory Schedule.weekly(
    List<Weekday> days, {
    required TimeOfDay at,
    TimeZone zone = TimeZone.utc,
  }) {
    if (days.isEmpty) throw ArgumentError.value(days, 'days', 'is empty');
    return Calendar._(
      zone,
      ScheduleDays.weekdays([for (final day in days) day.number]),
      _timesOf([at]),
    );
  }

  /// At [at], on [day] of each month, on the clocks of [zone].
  ///
  /// A month without [day], the 31st of April or a fifth Monday that does
  /// not come, is skipped.
  ///
  /// ```dart
  /// Schedule.monthly(MonthDay.last, at: const TimeOfDay(18));
  /// Schedule.monthly(const MonthDay.nth(2, Weekday.friday), at: const TimeOfDay(9));
  /// Schedule.monthly(const MonthDay.on(1), at: TimeOfDay.midnight, zone: TimeZone.europeParis);
  /// ```
  ///
  /// Throws an [ArgumentError] for a day or a time built at run time
  /// outside its bounds.
  factory Schedule.monthly(
    MonthDay day, {
    required TimeOfDay at,
    TimeZone zone = TimeZone.utc,
  }) {
    day.check();
    return Calendar._(zone, day.days, _timesOf([at]));
  }

  /// The first instant strictly after [after], in UTC.
  ///
  /// The loop calls it to know when to wake, and again after each
  /// occurrence; [after] itself is never answered, so `next(next(t))` moves
  /// forward.
  ///
  /// The instants are computed by the kit of `package:engine`, the same
  /// computation a TypeScript instance of the fleet reaches, so both name
  /// the same occurrence.
  ///
  /// ```dart
  /// Schedule.every(const Duration(minutes: 30)).next(DateTime.utc(2026, 10, 1, 9, 1)); // 09:30 UTC
  /// ```
  ///
  /// Throws a [StateError] when there is no occurrence within thirty years,
  /// which no factory builds.
  DateTime next(DateTime after) =>
      _computed.next(after) ??
      (throw StateError('This pattern has no occurrence in 30 years.'));

  /// This schedule as the kit computes it.
  CronSchedule get _computed;

  /// [times] as the `(hour, minute)` pairs the kit reads, after checking
  /// each.
  static List<(int, int)> _timesOf(List<TimeOfDay> times) {
    for (final time in times) {
      time.check();
    }
    return [for (final time in times) (time.hour, time.minute)];
  }
}

/// A schedule that fires at a fixed period, on the grid of the Unix epoch,
/// built by [Schedule.every].
///
/// ```dart
/// final every30 = Schedule.every(const Duration(minutes: 30)) as Every;
/// every30.period; // 30 minutes
/// ```
final class Every extends Schedule {
  /// A schedule firing every [period], a whole number of minutes, at least
  /// one.
  ///
  /// Throws an [ArgumentError] otherwise.
  Every(this.period) : _computed = CronSchedule.every(_checked(period));

  /// The time between two occurrences.
  final Duration period;

  @override
  final CronSchedule _computed;

  /// [period], after checking it is a whole number of minutes, at least
  /// one.
  static Duration _checked(Duration period) {
    if (period < const Duration(minutes: 1) ||
        period.inMicroseconds % Duration.microsecondsPerMinute != 0) {
      throw ArgumentError.value(
        period,
        'period',
        'must be a whole number of minutes',
      );
    }
    return period;
  }
}

/// A schedule that fires at times of the calendar, in a time zone, built by
/// [Schedule.hourly], [Schedule.daily], [Schedule.weekdays],
/// [Schedule.weekly] or [Schedule.monthly].
///
/// It fires at the earliest instant any of its times names, which is how
/// `Schedule.daily(const [TimeOfDay(8), TimeOfDay(20, 30)])` fires twice a
/// day.
final class Calendar extends Schedule {
  /// The schedule of [times] on [days], read on the clocks of [zone].
  Calendar._(this.zone, ScheduleDays days, List<(int, int)> times)
    : _computed = CronSchedule.calendar(
        zone: zone.name,
        days: days,
        times: times,
      );

  /// The time zone whose clocks the times are read on.
  final TimeZone zone;

  @override
  final CronSchedule _computed;
}
