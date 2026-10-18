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
import 'package:scribe/src/capabilities/primitives/cron/run/cron_try.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/outcome.dart';
import 'package:scribe/src/capabilities/shared/failure_log.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the crons, whose lines carry the scope `cron`.
const Logger _log = Logger('cron');

/// The observer that writes each try to the log: one line when it ends, is
/// retried or is skipped, nothing when it starts.
///
/// The log is where an operator looks first, and where the full error, message
/// and stack trace, is kept, since the state and the callbacks keep only its
/// type.
///
/// The lines and their levels:
///
/// | News | Level | Message |
/// | --- | --- | --- |
/// | [TryEnded], succeeded | INFO | `occurrence ran` |
/// | [TryEnded], failed | ERROR | `occurrence failed`, with the error |
/// | [TryEnded], timed out | ERROR | `occurrence timed out, its work is asked to stop` |
/// | [TryRetried] | WARNING | `attempt failed, retried later` |
/// | [TrySkipped], paused | INFO | `occurrence skipped, paused` |
/// | [TrySkipped], other | WARNING | one message per [CronSkip] |
/// | [TrySkipped], with an error | WARNING for an [Exception], ERROR with its trace otherwise | the message of its [CronSkip] |
///
/// Every line carries the fields of the try: the cron, the occurrence, and the
/// number of the try from the second one on.
///
/// `Scheduler` puts it first in its chain; nothing else needs to.
final class LogObserver implements CronObserver {
  /// The observer of the log, which holds nothing.
  const LogObserver();

  @override
  Future<void> hear(CronNews news) async {
    switch (news) {
      case TryStarted():
        return;
      case TryRetried(:final attempt, :final failure, :final retryAt):
        _log.warning(
          'attempt failed, retried later',
          fields: {
            ...attempt.fields,
            'reason': '${failure.error}',
            'retry_at': retryAt.toIso8601String(),
          },
        );
      case TryEnded(:final attempt, :final outcome):
        _ended(attempt, outcome);
      case TrySkipped():
        _skipped(news);
    }
  }

  /// Writes how [attempt] ended in [outcome], with how long it ran.
  static void _ended(CronTry attempt, Outcome outcome) {
    final fields = {
      ...attempt.fields,
      'duration_ms': outcome.duration.inMilliseconds,
    };
    switch (outcome) {
      case Succeeded():
        _log.info('occurrence ran', fields: fields);
      case TimedOut():
        _log.error(
          'occurrence timed out, its work is asked to stop',
          fields: fields,
        );
      case Failed(:final error, :final stackTrace):
        _log.error(
          'occurrence failed',
          fields: fields,
          error: error,
          stackTrace: stackTrace,
        );
    }
  }

  /// Writes why the try of [skip] did not run, at the level its reason and
  /// its error call for.
  static void _skipped(TrySkipped skip) {
    final message = _skipMessage(skip.reason);
    final fields = skip.attempt.fields;
    if (skip.error case final error?) {
      _log.failure(message, fields, error, skip.stackTrace ?? StackTrace.empty);
    } else if (skip.reason == CronSkip.paused) {
      _log.info(message, fields: fields);
    } else {
      _log.warning(message, fields: fields);
    }
  }

  /// The line logged for a try skipped for [reason].
  static String _skipMessage(CronSkip reason) => switch (reason) {
    CronSkip.paused => 'occurrence skipped, paused',
    CronSkip.runningHere => 'previous occurrence still running here, skipped',
    CronSkip.runningElsewhere =>
      'previous occurrence still running elsewhere, skipped',
    CronSkip.lockFailed => 'occurrence skipped, the lock could not be taken',
    CronSkip.retryDropped => 'retry dropped, the next occurrence came first',
    CronSkip.pauseUnread => 'occurrence skipped, the pause could not be read',
  };
}
