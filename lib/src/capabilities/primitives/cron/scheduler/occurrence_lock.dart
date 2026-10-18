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

import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/cron_keys.dart';
import 'package:scribe/src/capabilities/storage/cache/distributed_lock.dart';

/// The lock that gives one occurrence of a cron to one instance of the fleet,
/// `cron:lock:<name>:<instant>`.
///
/// Every instance reaches 03:00 at the same moment, and each would run the
/// occurrence. The first to take this lock runs it; the others leave it.
///
/// The key names the cron and the instant of the occurrence, so each
/// occurrence has its own lock. It is never released: it is held until the next
/// occurrence, with the timeout of the cron as a floor. Released at the end of
/// the work, it would let a slower instance take the same occurrence a moment
/// later and run it again; held that long, it also tells an instance that
/// starts whether an occurrence it would catch up already ran.
///
/// The loop claims it once the occurrence is due, and runs the occurrence only
/// when the claim succeeds.
///
/// ```dart
/// if (await OccurrenceLock(CronTry(cron, occurrence)).claim()) {
///   // this instance runs the occurrence
/// }
/// ```
final class OccurrenceLock {
  /// The lock of the occurrence [attempt] tries.
  OccurrenceLock(CronTry attempt)
    : _lock = DistributedLock(
        CronKeys(attempt.cron.name).occurrence(attempt.occurrence),
        hold: _holdFor(attempt),
      );

  /// The lock in Valkey, under the key of the occurrence.
  final DistributedLock _lock;

  /// Takes the lock, and answers whether this instance has the occurrence.
  ///
  /// Throws what the cache store throws when Valkey does not answer; the loop
  /// then skips the occurrence.
  Future<bool> claim() => _lock.claim();

  /// How long the lock of [attempt] is held: until the next occurrence, or the
  /// timeout of the cron when that is longer.
  static Duration _holdFor(CronTry attempt) {
    final cron = attempt.cron;
    final gap = cron.scheduled
        .next(attempt.occurrence)
        .difference(attempt.occurrence);
    return gap > cron.timeLimit ? gap : cron.timeLimit;
  }
}
