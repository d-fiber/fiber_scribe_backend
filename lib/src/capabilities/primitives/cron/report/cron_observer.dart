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

/// A reader told how the tries of the crons go, such as the log, the state in
/// Valkey or the cron events.
///
/// Running a try and saying how it went are two jobs. Without this interface,
/// the runner would write the log, the state and the events itself, and every
/// new reader of the tries, a metrics exporter, a trace, would mean editing the
/// runner. With it, the runner tells one observer each [CronNews], and a new
/// reader is one more implementation added to the chain of `Scheduler`;
/// neither the loop nor the runner changes.
///
/// An observer hears four moments of a try, the subclasses of [CronNews], and
/// matches on them; the compiler checks that it handles each. An observer
/// should not throw: it logs its own failure, since what it reports never stops
/// a cron. One that throws anyway is caught by `ObserverChain`, logged as an
/// error, and the next observer is told all the same.
///
/// It has a single member and stays a class rather than a function type: the
/// chain names a failing observer by its type in `observer failed`, which a
/// closure would leave as `Closure`.
///
/// An implementation switches on the news, returning at once for the moments
/// that do not concern it.
///
/// ```dart
/// final class MetricsObserver implements CronObserver {
///   const MetricsObserver();
///
///   @override
///   Future<void> hear(CronNews news) async {
///     switch (news) {
///       case TryRetried(:final attempt):
///         metrics.count('cron.retried', tags: {'cron': attempt.cron.name});
///       case TryEnded(:final outcome):
///         metrics.time('cron.duration', outcome.duration);
///       case TrySkipped(:final reason):
///         metrics.count('cron.skipped', tags: {'reason': reason.name});
///       case TryStarted():
///         return;
///     }
///   }
/// }
/// ```
// ignore: one_member_abstracts
abstract interface class CronObserver {
  /// Hears [news] about a try.
  ///
  /// A try that is retried is told as a [TryRetried] and never as a
  /// [TryEnded]: a [TryEnded] tells an occurrence once, at its last try.
  Future<void> hear(CronNews news);
}
