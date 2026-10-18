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

/// A time of day, an hour and a minute, as a schedule reads it on the
/// clocks of its zone.
///
/// A time written `'08:00'` can be mistyped as `'8:00'`, `'24:00'` or `'8h'`,
/// and the mistake shows only when the server starts. A [TimeOfDay] has no
/// format to get wrong, and a constant one is checked by the compiler:
/// `const TimeOfDay(25, 0)` does not compile.
///
/// It is an hour from 0 to 23 and a minute from 0 to 59, local to the zone of
/// the schedule that reads it. Two times with the same hour and minute are
/// equal. A time built at run time, `TimeOfDay(hour)` from a setting, is
/// checked again by the schedule that receives it, since the assertions of
/// the constructor are off in a production build.
///
/// It is written as a constant and given to a schedule.
///
/// ```dart
/// Schedule.daily(const [TimeOfDay(8), TimeOfDay(20, 30)], zone: TimeZone.europeParis);
/// Schedule.weekdays(const TimeOfDay(9, 0));
/// ```
@immutable
final class TimeOfDay {
  /// The time [hour]:[minute], [hour] from 0 to 23 and [minute] from 0 to
  /// 59.
  ///
  /// ```dart
  /// const TimeOfDay(8);      // 08:00
  /// const TimeOfDay(18, 30); // 18:30
  /// const TimeOfDay(24);     // does not compile
  /// ```
  const TimeOfDay(this.hour, [this.minute = 0])
    : assert(hour >= 0 && hour <= 23, 'an hour goes from 0 to 23'),
      assert(minute >= 0 && minute <= 59, 'a minute goes from 0 to 59');

  /// Midnight, 00:00, the start of a day.
  static const TimeOfDay midnight = TimeOfDay(0);

  /// The hour, 0 to 23.
  final int hour;

  /// The minute of the hour, 0 to 59.
  final int minute;

  /// Throws an [ArgumentError] unless this time is a real time of day.
  ///
  /// A constant time never fails it; a time built at run time in a
  /// production build, where the assertions of the constructor are off,
  /// can.
  @internal
  void check() {
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      throw ArgumentError.value(this, 'time', 'must be 00:00 to 23:59');
    }
  }

  @override
  bool operator ==(Object other) =>
      other is TimeOfDay && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);

  /// This time as `HH:mm`, such as `08:05`.
  @override
  String toString() =>
      '${'$hour'.padLeft(2, '0')}:${'$minute'.padLeft(2, '0')}';
}
