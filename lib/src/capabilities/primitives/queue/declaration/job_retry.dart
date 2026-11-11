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
import 'package:scribe/src/types/values/backoff.dart';

/// The wait before a job that failed [attempt] with [error] is tried
/// again, or `null` for the queue's doubling wait.
typedef RetryWait = Duration? Function(Object error, int attempt);

/// How a queue tries a failed job again: how many times, and how long it
/// waits before each try.
///
/// A job that calls a provider fails now and then for a reason that passes in
/// a few seconds. Trying again soon saves the job; trying too often or too
/// long piles work onto a service that is down. Its name sets it apart from
/// `CronRetry`, the retries of a cron, which give up at the next occurrence.
///
/// It allows up to [retries] more tries, waiting [first] before the first and
/// twice as long before each next one up to [max], minus a random part of at
/// most half, the spread wait of a [Backoff]; or what [wait] chooses for the
/// error.
///
/// The queue builds it from its settings, and the consumer asks it after each
/// failure.
///
/// ```dart
/// final policy = JobRetry(retries: 3);
/// policy.exhausted(4); // true: the fourth try was the last
/// policy.chosenAfter(StateError('busy'), 2); // null: no wait chosen
/// policy.delayFor(2); // between 1 and 2 seconds
/// ```
@immutable
final class JobRetry {
  /// A policy of [retries] more tries, waiting from [first] up to [max],
  /// or what [wait] chooses.
  const JobRetry({
    this.retries = 5,
    this.first = const Duration(seconds: 1),
    this.max = const Duration(minutes: 5),
    this.wait,
  });

  /// How many times a failed job is tried again before it goes to the
  /// dead-letter queue.
  final int retries;

  /// The wait before the first retry.
  final Duration first;

  /// The longest wait between two tries.
  final Duration max;

  /// The wait chosen by the project for an error, or `null` when the
  /// doubling wait always applies.
  final RetryWait? wait;

  /// Whether a job that failed [attempt] has no try left.
  bool exhausted(int attempt) => attempt > retries;

  /// The wait [wait] chooses before a job that failed [attempt] with
  /// [error] is tried again, or `null` when there is no [wait] or it
  /// chooses none, for [delayFor] to apply.
  ///
  /// A negative wait counts as none. What [wait] throws comes out of here
  /// as it is: [wait] is code of the project, and the consumer that asks
  /// logs its failure and keeps [delayFor].
  Duration? chosenAfter(Object error, int attempt) {
    final chosen = wait?.call(error, attempt);
    if (chosen == null) return null;
    return chosen < Duration.zero ? Duration.zero : chosen;
  }

  /// The doubling wait before [attempt] is tried again.
  ///
  /// It doubles from [first] up to [max], and a random part of at most half
  /// is taken off, so that jobs failing together do not all come back
  /// together.
  Duration delayFor(int attempt) =>
      Backoff(first, max: max).spreadAfter(attempt);
}
