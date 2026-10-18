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

/// A function that answers the current instant.
typedef TimeSource = DateTime Function();

/// The one place every rule that depends on time reads the current instant.
///
/// A lifetime, a freshness window, a cron slot or a penalty reads
/// [Clock.now], never `DateTime.now()`, so that a test moves time forward
/// instead of waiting for it. A test that waits is a slow test, and a slow
/// test is one nobody runs.
///
/// ```dart
/// final clock = FixedClock(DateTime.utc(2026, 10));
/// Clock.use(clock.now);
/// clock.advance(const Duration(minutes: 5));
/// ```
abstract final class Clock {
  /// The source [now] reads, the system clock until [use] replaces it.
  static TimeSource _source = _system;

  /// The current instant of the system clock, in UTC.
  static DateTime _system() => DateTime.now().toUtc();

  /// The current instant, in UTC.
  static DateTime now() => _source();

  /// Makes [source] answer every later [now], and returns the previous one.
  ///
  /// Returning the previous source lets a test put it back when it ends.
  static TimeSource use(TimeSource source) {
    final previous = _source;
    _source = source;
    return previous;
  }

  /// Puts the system clock back.
  static void reset() => _source = _system;
}
