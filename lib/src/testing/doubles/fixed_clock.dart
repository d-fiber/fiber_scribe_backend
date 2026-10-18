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

/// A clock that only moves when told to, for tests.
///
/// A lifetime, an expiration or a block measured on the system clock would
/// make a test wait for real or depend on when it runs. Every time read
/// through `Clock.now` comes from the source a test hands to `Clock.use`, and
/// this clock is that source.
///
/// ```dart
/// final clock = FixedClock(DateTime.utc(2026, 10));
/// Clock.use(clock.now);
/// clock.advance(const Duration(minutes: 5));
/// Clock.now(); // 2026-10-01 00:05:00 UTC
/// ```
final class FixedClock {
  /// A clock stopped at [start], converted to UTC.
  FixedClock(DateTime start) : _now = start.toUtc();

  /// The instant this clock is stopped at, in UTC.
  DateTime _now;

  /// The instant this clock is stopped at.
  DateTime now() => _now;

  /// Moves this clock forward by [duration].
  void advance(Duration duration) => _now = _now.add(duration);
}
