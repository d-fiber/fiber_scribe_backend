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

/// A rate limit: a name, a burst, and how fast the allowance comes back.
///
/// The penalty doubles at each repeat offence, up to [maxPenalty]. A bucket
/// keyed on an IP address punishes everyone behind that address, a school or
/// an office, so a limit counted on addresses passes a low [maxPenalty].
///
/// ```dart
/// const readOrders = RateLimit(
///   key: 'orders:read',
///   limit: 30,
///   window: Duration(minutes: 1),
/// );
/// ```
@immutable
final class RateLimit {
  /// A limit named [key] of [limit] calls, fully restored over [window].
  ///
  /// A constant limit of fewer than one call does not compile. A limit
  /// built at run time, from a setting, is checked by [check] when the
  /// server compiles its routes, since the assertions of a constructor are
  /// off in a production build: a negative [limit] or a zero [window] would
  /// otherwise let every call through.
  const RateLimit({
    required this.key,
    required this.limit,
    required this.window,
    this.penalty = const Duration(minutes: 1),
    this.maxPenalty = const Duration(days: 1),
    this.strikeMemory = const Duration(hours: 24),
    this.failOpen = true,
  }) : assert(limit > 0, 'A limit allows at least one call');

  /// The name every bucket of this limit carries, unique in the process.
  ///
  /// A route names its limit rather than using its path, so that
  /// `/orders/1` and `/orders/2` share one limit instead of one each.
  final String key;

  /// How many calls may come in a burst, and come back over a [window].
  final int limit;

  /// The time the whole allowance takes to come back.
  final Duration window;

  /// How long the first block lasts, before any doubling.
  final Duration penalty;

  /// The longest a block may last.
  final Duration maxPenalty;

  /// How long a block counts against the next one, for the doubling.
  final Duration strikeMemory;

  /// Whether a call may still pass when the shared measure is out of reach.
  ///
  /// True by default, so that a cache outage does not take the whole
  /// service down; the Valkey limiter then counts on each instance. A limit
  /// that protects against guessing, such as a sign-in, says false: without
  /// a shared measure, nothing is let through.
  final bool failOpen;

  /// Throws an [ArgumentError] unless this limit can limit something.
  ///
  /// It needs at least one call, a [window] and a [penalty] of at least a
  /// millisecond, the unit Valkey counts in, a [maxPenalty] of at least
  /// [penalty], and a [strikeMemory] that is not negative. A constant limit
  /// of fewer than one call never reaches it; a limit built at run time in
  /// a production build, where the assertions of the constructor are off,
  /// can. `Endpoints` checks the limit of each route when the server
  /// starts, and the Valkey limiter every limit it counts, a queue's
  /// included.
  ///
  /// ```dart
  /// RateLimit(key: 'x', limit: -1, window: const Duration(minutes: 1))
  ///     .check(); // throws
  /// ```
  @internal
  void check() {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'must allow at least one call');
    }
    if (window < _shortest || penalty < _shortest) {
      throw ArgumentError.value(
        key,
        'limit',
        'needs a window and a penalty of at least a millisecond',
      );
    }
    if (maxPenalty < penalty || strikeMemory < Duration.zero) {
      throw ArgumentError.value(
        key,
        'limit',
        'needs a maxPenalty of at least its penalty and a strikeMemory of '
            'zero or more',
      );
    }
  }

  /// The shortest window or penalty, a millisecond, the unit Valkey counts
  /// in.
  static const _shortest = Duration(milliseconds: 1);
}
