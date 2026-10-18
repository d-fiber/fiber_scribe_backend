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
import 'package:scribe/src/capabilities/primitives/cron/cron_event.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/outcome.dart';

/// One piece of news about a try of a cron, which the runner and the loop
/// tell every `CronObserver`.
///
/// A try starts, is retried, ends or is skipped, and each of these moments
/// carries its own facts: an instant, a failure and the instant of its retry,
/// an outcome, a reason. One sealed type holds the four, each with only its
/// own fields, so an observer matches on it and the compiler checks the match
/// is complete: a fifth moment added here is a compile error in every
/// observer that does not handle it yet, and no observer reads a field that
/// its moment leaves empty.
///
/// The moments are [TryStarted], [TryRetried], [TryEnded] and [TrySkipped];
/// each names its [attempt].
///
/// ```dart
/// await observer.hear(TryStarted(attempt, Clock.now()));
/// switch (news) {
///   case TryEnded(:final outcome):
///     log.info('ended', fields: {'status': outcome.status.name});
///   case TryStarted() || TryRetried() || TrySkipped():
///     return;
/// }
/// ```
@immutable
sealed class CronNews {
  /// News about [attempt].
  const CronNews(this.attempt);

  /// The try the news is about.
  final CronTry attempt;
}

/// The try started at [at], once it holds the running lease and a slot.
final class TryStarted extends CronNews {
  /// The start of [attempt] at [at].
  const TryStarted(super.attempt, this.at);

  /// When the work started, on the clock of this instance.
  final DateTime at;
}

/// The try failed in [failure], and the same occurrence is tried again at
/// [retryAt].
///
/// A try that is retried is told here and never as a [TryEnded]: a
/// [TryEnded] tells an occurrence once, at its last try.
final class TryRetried extends CronNews {
  /// The failure of [attempt] in [failure], retried at [retryAt].
  const TryRetried(super.attempt, this.failure, this.retryAt);

  /// How the try failed, with what it threw.
  final Failed failure;

  /// When the next try of the same occurrence starts.
  final DateTime retryAt;
}

/// The try ended in [outcome], the last try of its occurrence: a success, a
/// failure with no retry left, or a timeout.
final class TryEnded extends CronNews {
  /// The end of [attempt] in [outcome].
  const TryEnded(super.attempt, this.outcome);

  /// How the try ended.
  final Outcome outcome;
}

/// The try did not run, for [reason].
///
/// [error] and [stackTrace] are there when a failure caused the skip, such as
/// the exception of a Valkey that did not answer or the `StateError` of a
/// closed client when the lock could not be taken.
final class TrySkipped extends CronNews {
  /// The skip of [attempt] for [reason], caused by [error] thrown at
  /// [stackTrace] when there is one.
  const TrySkipped(
    super.attempt,
    this.reason, {
    this.error,
    this.stackTrace,
  });

  /// Why the try did not run.
  final CronSkip reason;

  /// What was thrown and caused the skip, or null when nothing failed.
  final Object? error;

  /// Where [error] was thrown, or null without an [error].
  final StackTrace? stackTrace;
}
