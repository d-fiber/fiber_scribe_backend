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

import 'package:scribe/src/capabilities/primitives/cron/report/cron_news.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/cron_observer.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/state_store.dart';
import 'package:scribe/src/capabilities/shared/failure_log.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the crons, whose lines carry the scope `cron`.
const Logger _log = Logger('cron');

/// The observer that keeps the last try and the last success of each cron in
/// the store of the state, through [StateStore].
///
/// It is what `CronCapability.states()` reads, and what lets any instance, or a monitor
/// behind a route, see how a cron went whichever instance ran it.
///
/// A try is written when it starts, `running`, and again when it ends or is
/// retried, with how it ended. A skip writes nothing: the last try stays the
/// last try. A write that fails, whatever it throws, is logged as `state not
/// written` and the cron goes on: the state is there to watch the crons, and
/// never stops one. An [Exception] of the store is a warning; anything else, such
/// as the `StateError` of a closed client, is an error with its trace.
///
/// `Scheduler` puts it in its chain after the log.
final class StateObserver implements CronObserver {
  /// The observer of the state, which holds nothing.
  const StateObserver();

  @override
  Future<void> hear(CronNews news) => switch (news) {
    TryStarted(:final attempt, :final at) => _write(
      attempt,
      () => StateStore.current.started(attempt, at),
    ),
    TryRetried(:final attempt, :final failure) => _write(
      attempt,
      () => StateStore.current.ended(attempt, failure),
    ),
    TryEnded(:final attempt, :final outcome) => _write(
      attempt,
      () => StateStore.current.ended(attempt, outcome),
    ),
    TrySkipped() => Future<void>.value(),
  };

  /// Runs [write], and logs rather than throws whatever the store throws,
  /// naming [attempt].
  Future<void> _write(CronTry attempt, Future<void> Function() write) async {
    try {
      await write();
    } on Object catch (error, stackTrace) {
      _log.failure('state not written', attempt.fields, error, stackTrace);
    }
  }
}
