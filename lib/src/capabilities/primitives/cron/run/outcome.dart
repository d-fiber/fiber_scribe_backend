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
import 'package:scribe/src/capabilities/primitives/cron/run/cron_status.dart';

/// How a try of a cron ended, with when it started and ended.
///
/// A try ends in one of three ways that the rest of scribe treats differently.
/// The log writes a different line for each, the state records a different
/// status, the callbacks hear a success or a failure, and only a failure may be
/// retried. One sealed type carries the difference, so each reader matches on
/// it and the compiler checks the match is complete: a fourth way of ending
/// added here is a compile error everywhere it is not handled yet.
///
/// The three cases are [Succeeded], [Failed] with what was thrown, and
/// [TimedOut]. Each knows its [status], its [duration], and its [error] when
/// there is one.
///
/// A reader switches on it, and the compiler refuses a missing case.
///
/// ```dart
/// switch (outcome) {
///   case Succeeded():
///     log.info('ran in ${outcome.duration}');
///   case Failed(:final error):
///     log.error('failed', error: error);
///   case TimedOut():
///     log.error('timed out');
/// }
/// ```
@immutable
sealed class Outcome {
  /// An outcome of a try that started at [startedAt] and ended at [endedAt].
  const Outcome(this.startedAt, this.endedAt);

  /// When the work started, on the clock of the instance that ran it.
  final DateTime startedAt;

  /// When the work returned, threw, or was given up.
  final DateTime endedAt;

  /// How long the work ran, or was waited for when it timed out.
  Duration get duration => endedAt.difference(startedAt);

  /// The status this outcome is recorded under, in the state and the callbacks.
  CronStatus get status;

  /// What the work threw, null unless it failed.
  Object? get error => null;
}

/// The work returned without throwing.
final class Succeeded extends Outcome {
  /// A try that returned at [endedAt].
  const Succeeded(super.startedAt, super.endedAt);

  @override
  CronStatus get status => CronStatus.succeeded;
}

/// The work threw [error].
///
/// It is the only outcome a cron with `CronClient.retry` tries again; the type of
/// [error] reaches the state and the callbacks, its message only the log.
final class Failed extends Outcome {
  /// A try that threw [error], with [stackTrace], at [endedAt].
  const Failed(super.startedAt, super.endedAt, this.error, this.stackTrace);

  @override
  final Object error;

  /// Where [error] was thrown, written to the log.
  final StackTrace stackTrace;

  @override
  CronStatus get status => CronStatus.failed;
}

/// The work outlived its timeout and was asked to stop.
///
/// The try is told as ended at the timeout, while its work may still run: the
/// work keeps the running lease and its slot until it really ends. It is never
/// retried, since its failure is already final for the state and the callbacks,
/// and a retry could only start once the work ends, which it may never do.
final class TimedOut extends Outcome {
  /// A try given up at [endedAt].
  const TimedOut(super.startedAt, super.endedAt);

  @override
  CronStatus get status => CronStatus.timedOut;
}
