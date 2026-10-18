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

/// A delay before each occurrence of a cron, drawn from its name and its
/// instant, at most [max].
///
/// CronCapability declared `Schedule.hourly()` or
/// `Schedule.daily(const [TimeOfDay.midnight])` all start at the same second,
/// and hit the database and the services they call together. A jitter spreads
/// them over the first minutes of the hour.
///
/// The delay is not random. It is a hash of the name of the cron and of
/// the instant of the occurrence, so every instance of the fleet draws the same
/// delay for the same occurrence, wakes at the same moment, and lets the lock
/// decide as it would without a jitter; drawn at random on each instance, it
/// would simply let the earliest one win. Two crons sharing an instant draw two
/// different delays, which is what spreads them. The lock and
/// `CronRun.occurrence` keep the scheduled instant, not the delayed one.
///
/// A cron sets it by cascade, and the loop asks it when an occurrence
/// starts.
///
/// ```dart
/// c
///   ..schedule(Schedule.hourly())
///   ..jitter(const Duration(minutes: 5));
/// ```
@immutable
final class Jitter {
  /// A delay of at most [max].
  ///
  /// Throws an [ArgumentError] for a [max] that is not positive.
  Jitter(this.max) {
    if (max <= Duration.zero) {
      throw ArgumentError.value(max, 'max', 'must be positive');
    }
  }

  /// The longest delay, exclusive.
  final Duration max;

  /// The instant [occurrence] of the cron [name] starts at, the next occurrence
  /// coming at [following].
  ///
  /// The delay stays below both [max] and the time to [following], so that
  /// occurrences keep their order even when [max] is longer than the period.
  ///
  /// ```dart
  /// final jitter = Jitter(const Duration(minutes: 10));
  /// jitter.startOf('report', DateTime.utc(2026, 10, 1, 10), DateTime.utc(2026, 10, 1, 11));
  /// // the same instant between 10:00 and 10:10 on every instance
  /// ```
  DateTime startOf(String name, DateTime occurrence, DateTime following) {
    final gap = following.difference(occurrence);
    final bound = (max < gap ? max : gap).inMilliseconds;
    final delay = _draw('$name@${occurrence.millisecondsSinceEpoch}') % bound;
    return occurrence.add(Duration(milliseconds: delay));
  }

  /// A number drawn from [text], the same on every instance and in every
  /// version of Dart: the 32-bit FNV-1a hash of its code units.
  ///
  /// `String.hashCode` is not used, since nothing promises it stays the same
  /// across processes.
  static int _draw(String text) {
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash;
  }
}
