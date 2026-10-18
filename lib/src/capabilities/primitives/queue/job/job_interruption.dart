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

/// An end a handler gives its job by throwing, other than success or a
/// failure to retry.
///
/// A handler only says two things by itself, done when it returns and
/// failed when it throws, and a failure is tried again. Some jobs must not
/// be: a card the bank declined will be declined again, and six tries only
/// delay the moment someone looks at it. Others must wait without counting
/// as a failure: a provider that answers "too many requests, come back in
/// a minute" did not fail the job.
///
/// [JobDiscarded] sends the job to the dead-letter queue at once,
/// without another try; [JobSnoozed] runs it again after a wait, at the
/// same attempt. The class is sealed, so the consumer handles each of them.
///
/// A handler throws one to end its job this way.
///
/// ```dart
/// @queue
/// QueueClient<Charge> charges(QueueClientBuilder<Charge> q) => q
///   ..handle((message) async {
///     final response = await bank.charge(message.data);
///     if (response.declined) throw const JobDiscarded('card declined');
///     if (response.retryAfter case final wait?) throw JobSnoozed(wait);
///   });
/// ```
@immutable
sealed class JobInterruption implements Exception {
  /// An interruption, built by a subclass.
  const JobInterruption();
}

/// A job its handler gave up on: it goes to the dead-letter queue without
/// another try.
///
/// Throw it when trying again cannot help, because the input is wrong or
/// the outside world said no for good; the dead-letter queue keeps the job
/// for someone to look at. In a batched queue, it discards the whole batch.
final class JobDiscarded extends JobInterruption {
  /// A discard explained by [reason].
  const JobDiscarded(this.reason);

  /// Why the job cannot succeed, written to the log next to the job's
  /// identifier.
  ///
  /// It is read by whoever opens the dead-letter queue, so it names the
  /// cause and carries no personal data.
  final String reason;

  @override
  String toString() => 'JobDiscarded: $reason';
}

/// A job its handler put off: it runs again after [delay], at the same
/// attempt.
///
/// Throw it when the job did not fail but cannot run now, like a provider
/// asking to come back later: the try is not counted, so a job snoozed
/// ten times still has all its retries. A job that snoozes on every run
/// never ends, so the handler bounds it itself, with a date in the job for
/// instance. In a batched queue, it puts off the whole batch.
final class JobSnoozed extends JobInterruption {
  /// A snooze of [delay].
  ///
  /// Throws an [ArgumentError] when [delay] is not positive: a job runs
  /// again at once by failing.
  JobSnoozed(this.delay) {
    if (delay <= Duration.zero) {
      throw ArgumentError.value(delay, 'delay', 'must be positive');
    }
  }

  /// How long the job waits before its next run.
  final Duration delay;

  @override
  String toString() => 'JobSnoozed: $delay';
}
