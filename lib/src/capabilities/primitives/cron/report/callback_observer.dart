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

import 'package:scribe/src/capabilities/primitives/cron/cron_event.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/cron_news.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/cron_observer.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/cron_status.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/outcome.dart';
import 'package:scribe/src/capabilities/shared/callbacks.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the crons, whose lines carry the scope `cron`.
const Logger _log = Logger('cron');

/// The observer that calls the callbacks of the crons, and runs the reaction
/// of a cron to its failure, after the callbacks of [failed].
///
/// A project reacts to its crons without touching them: an alert when one
/// fails, a metric when one succeeds, an audit when one is skipped. It gives
/// its callbacks to `CronCapability.onStarted`, `onSucceeded`, `onFailed` and
/// `onSkipped`, which add them here, and they run on the instance that ran or
/// skipped the try.
///
/// Each news calls one list of callbacks, or none:
///
/// | News | Callbacks |
/// | --- | --- |
/// | [TryStarted] | [started] |
/// | [TryEnded], succeeded | [succeeded] |
/// | [TryEnded], failed or timed out | [failed], then `CronClient.onFailure` |
/// | [TryRetried] | none: a callback hears a failure once |
/// | [TrySkipped] | [skipped], with the reason |
///
/// A news nobody listens to does not even build its [CronEvent]. A callback
/// or a reaction that throws is logged and the cron goes on: a callback
/// reports on a cron, and never stops one.
///
/// `Scheduler` puts it last in its chain, after the log and the state, so a
/// callback that reads `CronCapability.states` sees the try it hears about.
///
/// ```dart
/// CronCapability.onFailed((event) async => alerts.send(event.cron));
/// ```
final class CallbackObserver implements CronObserver {
  /// The observer of the callbacks, which holds nothing of its own.
  const CallbackObserver();

  /// The callbacks told when a try starts.
  static final Callbacks<CronEvent> started = Callbacks('started', _log);

  /// The callbacks told when a try returns.
  static final Callbacks<CronEvent> succeeded = Callbacks('succeeded', _log);

  /// The callbacks told when an occurrence fails for good.
  static final Callbacks<CronEvent> failed = Callbacks('failed', _log);

  /// The callbacks told when an occurrence does not run.
  static final Callbacks<CronEvent> skipped = Callbacks('skipped', _log);

  /// Forgets every callback, for the reset of tests.
  static void clear() {
    for (final callbacks in [started, succeeded, failed, skipped]) {
      callbacks.clear();
    }
  }

  @override
  Future<void> hear(CronNews news) => switch (news) {
    TryStarted(:final attempt) => started.tell(
      () => _event(attempt, status: CronStatus.running),
      attempt.fields,
    ),
    TryRetried() => Future<void>.value(),
    TryEnded(:final attempt, :final outcome) => _ended(attempt, outcome),
    TrySkipped(:final attempt, :final reason) => skipped.tell(
      () => _event(attempt, skip: reason),
      attempt.fields,
    ),
  };

  /// Tells how [attempt] ended in [outcome], and runs the reaction of its cron
  /// after a failure or a timeout, logging rather than throwing what the
  /// reaction throws.
  static Future<void> _ended(CronTry attempt, Outcome outcome) async {
    CronEvent event() => _event(
      attempt,
      status: outcome.status,
      duration: outcome.duration,
      error: outcome.error,
    );
    if (outcome is Succeeded) return succeeded.tell(event, attempt.fields);
    final failure = event();
    await failed.tell(() => failure, attempt.fields);
    try {
      await attempt.cron.failed(failure);
    } on Object catch (error, stackTrace) {
      _log.error(
        'failure reaction failed',
        fields: attempt.fields,
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// The event that tells [attempt], with how it ended or why it was skipped;
  /// of an [error], only its type.
  static CronEvent _event(
    CronTry attempt, {
    CronStatus? status,
    Duration? duration,
    Object? error,
    CronSkip? skip,
  }) => CronEvent(
    cron: attempt.cron.name,
    occurrence: attempt.occurrence,
    attempt: attempt.number,
    status: status,
    duration: duration,
    error: error == null ? null : '${error.runtimeType}',
    skip: skip,
  );
}
