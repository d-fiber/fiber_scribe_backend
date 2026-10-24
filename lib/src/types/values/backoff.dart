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

import 'dart:math';

import 'package:meta/meta.dart';

/// A wait that doubles after each failure in a row, from a first wait up to a
/// longest one.
///
/// Whatever fails over and over, a cron, a queue job, a reaction to a change,
/// a loop that polls a broker or a subscriber that reconnects to Valkey, must
/// not come back at once, which would hammer a service that is down, nor wait
/// the same long time after a failure that passes in a second. Doubling does
/// both: the first tries come soon, the later ones space out until [max] holds
/// them. Every one of them reads its wait here, so that a fix to the formula
/// reaches them all.
///
/// After the first failure in a row the wait is [first], after the second it
/// is twice that, and so on, never longer than [max]. The wait doubles at most
/// thirty times, so that a tiny [first] with a long [max] cannot overflow.
/// [spreadAfter] takes a random part, up to half, off that wait, for callers
/// that fail together and must not all come back at the same instant.
///
/// A caller keeps one, counts its failures in a row, and asks it for the wait
/// after each one.
///
/// ```dart
/// const backoff = Backoff(Duration(seconds: 10), max: Duration(minutes: 5));
/// backoff.after(1); // 10 seconds
/// backoff.after(3); // 40 seconds
/// backoff.after(9); // 5 minutes, the cap
/// backoff.spreadAfter(3); // between 20 and 40 seconds
/// ```
@immutable
final class Backoff {
  /// A wait of [first] after one failure, doubling up to [max].
  ///
  /// Each caller checks its own bounds: a [max] shorter than [first] makes
  /// every wait [max].
  const Backoff(this.first, {required this.max});

  /// The most times the wait doubles, which keeps the product inside the
  /// microseconds a [Duration] counts.
  static const int _maxDoublings = 30;

  /// The source of the random part [spreadAfter] takes off.
  static final Random _random = Random.secure();

  /// The wait after the first failure in a row.
  final Duration first;

  /// The longest wait, whatever the number of failures.
  final Duration max;

  /// The wait after [failures] failures in a row: [first] doubled
  /// `failures - 1` times, up to [max].
  ///
  /// A count below one gives [first].
  Duration after(int failures) {
    var wait = first;
    for (
      var doubling = 1;
      doubling < failures && doubling <= _maxDoublings && wait < max;
      doubling++
    ) {
      wait *= 2;
    }
    return wait < max ? wait : max;
  }

  /// The wait [after] gives for [failures], minus a random part of at most
  /// half of it, counted in milliseconds.
  ///
  /// Jobs that fail together, on a provider that went down for all of them,
  /// would otherwise all come back at the same instant and fail together
  /// again.
  ///
  /// The part is drawn as a fraction of the wait, so a wait of any length,
  /// a year included, spreads the same: [Random.nextInt] takes a bound of
  /// at most 2^32, which half of a wait over about 99 days passes.
  Duration spreadAfter(int failures) {
    final wait = after(failures).inMilliseconds;
    final spread = (_random.nextDouble() * (wait ~/ 2 + 1)).floor();
    return Duration(milliseconds: wait - spread);
  }
}
