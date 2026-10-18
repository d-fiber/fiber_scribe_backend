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

/// A set of whole numbers from 0 to 62, held in the bits of one integer.
///
/// A calendar pattern is searched thousands of times a day, for every cron,
/// on every instance. What it allows is a few small sets of numbers (the
/// minutes 0 to 59, the hours 0 to 23, the days 1 to 31), and asking "which is
/// the next allowed value from here" on a `Set<int>` costs a loop. On a
/// [BitSet] it costs a shift and a mask, and the set costs nothing more than
/// the integer it wraps: an extension type exists only at compile time.
///
/// Value `n` is in the set when bit `n` of the integer is 1. The set never
/// holds more than 63 values, which minutes, hours and days fit.
///
/// A set is built from a range or a single value, joined to others with `|`,
/// and walked with [firstFrom].
///
/// ```dart
/// final quarters = BitSet.range(0, 59, step: 15); // 0, 15, 30, 45
/// quarters.firstFrom(20);                          // 30
/// quarters.firstFrom(46);                          // null: next hour
/// (BitSet.of(1) | BitSet.of(15)).contains(15);     // true
/// ```
extension type const BitSet._(int _bits) {
  /// The set holding [value] alone, 0 to 62.
  ///
  /// Used for a day a choice names by itself, such as the last day of the
  /// month.
  ///
  /// ```dart
  /// BitSet.of(31).contains(31); // true
  /// ```
  factory BitSet.of(int value) => BitSet._(1 << value);

  /// The values from [from] to [to], both included, every [step].
  ///
  /// It is how a pattern allows a run of values, such as every hour of the day
  /// for `Schedule.hourly`, or every fifteenth minute.
  ///
  /// ```dart
  /// BitSet.range(9, 18);           // 9, 10, ..., 18
  /// BitSet.range(5, 59, step: 20); // 5, 25, 45
  /// ```
  factory BitSet.range(int from, int to, {int step = 1}) {
    var bits = 0;
    for (var value = from; value <= to; value += step) {
      bits |= 1 << value;
    }
    return BitSet._(bits);
  }

  /// The set with no value, the start of every union.
  ///
  /// ```dart
  /// items.fold(BitSet.empty, (all, item) => all | item);
  /// ```
  static const BitSet empty = BitSet._(0);

  /// Whether this set holds [value].
  ///
  /// ```dart
  /// BitSet.range(1, 5).contains(3); // true
  /// ```
  bool contains(int value) => _bits & (1 << value) != 0;

  /// The values of this set and of [other] together.
  ///
  /// It is how the hours of the times of a daily schedule that share a
  /// minute are gathered into one pattern.
  BitSet operator |(BitSet other) => BitSet._(_bits | other._bits);

  /// The lowest value of this set at or above [from], or null when there is
  /// none.
  ///
  /// It is the step of the search for the next instant of a pattern: from
  /// the current minute, the next allowed minute; when there is none, the
  /// search moves to the next hour.
  ///
  /// ```dart
  /// final minutes = BitSet.range(0, 59, step: 15);
  /// minutes.firstFrom(0);  // 0
  /// minutes.firstFrom(16); // 30
  /// minutes.firstFrom(50); // null
  /// ```
  @useResult
  int? firstFrom(int from) {
    final rest = _bits >> from;
    if (rest == 0) return null;
    return from + (rest & -rest).bitLength - 1;
  }
}
