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

/// A day of the week, as a weekly schedule or a day of the month names it.
///
/// A weekday written as a number is a trap: cron counts Sunday as 0,
/// `DateTime.weekday` as 7, and Monday is 1 in both. An enum has no number
/// to get wrong.
///
/// It names the seven days, each with the number cron gives it, from 0 for
/// Sunday to 6 for Saturday, which the calendar computations use.
///
/// A weekly or monthly schedule takes it by name.
///
/// ```dart
/// Schedule.weekly(const [Weekday.monday, Weekday.thursday], at: const TimeOfDay(9));
/// Schedule.monthly(const MonthDay.nth(2, Weekday.friday), at: const TimeOfDay(9));
/// ```
enum Weekday {
  /// Monday.
  monday(1),

  /// Tuesday.
  tuesday(2),

  /// Wednesday.
  wednesday(3),

  /// Thursday.
  thursday(4),

  /// Friday.
  friday(5),

  /// Saturday.
  saturday(6),

  /// Sunday.
  sunday(0);

  /// The day numbered [number], 0 for Sunday to 6 for Saturday.
  const Weekday(this.number);

  /// Monday to Friday, the days `Schedule.weekdays` fires on.
  static const List<Weekday> workdays = [
    monday,
    tuesday,
    wednesday,
    thursday,
    friday,
  ];

  /// The number cron gives this day, 0 for Sunday to 6 for Saturday.
  final int number;
}
