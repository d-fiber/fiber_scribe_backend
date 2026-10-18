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

import 'package:scribe/src/capabilities/primitives/cron/schedule/calendar/bit_set.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/calendar/calendar_month.dart';

/// The days of a month a calendar schedule fires on, as values 1 to 31.
///
/// A schedule restricts its days in one of two ways, by days of the week
/// (`Schedule.weekly`) or by a day of the month (`Schedule.monthly`), and the
/// search for the next instant must not care which. Both give it a function
/// of this type, and the search calls it once per month it visits.
///
/// Given a month, it answers the days of it that fire. A month where nothing
/// fires, such as February for the 30th, answers [BitSet.empty], and the
/// search moves on to the next month.
///
/// `MonthDay.daysIn` and `WeekdaySet.daysIn` are both one.
///
/// ```dart
/// final DaySelection fridays = WeekdaySet(const [Weekday.friday]).daysIn;
/// fridays(CalendarMonth(2026, 11)); // {6, 13, 20, 27}
/// ```
typedef DaySelection = BitSet Function(CalendarMonth month);
