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

import 'dart:async';

import 'package:meta/meta.dart';
import 'package:scribe/src/types/scope/system.dart';

/// One try of an occurrence of a cron, as its work sees it: the argument of the
/// function a cron runs.
///
/// A cron runs outside any request, so its work has no caller, no account, and
/// nothing to tell it which occurrence it serves or when to give up. A
/// `CronRun` carries the three things it needs instead:
///
/// - [system], the proof that lets it read and write tables owned by accounts,
///   past their owner filter;
/// - [occurrence] and [attempt], which say which occurrence this is and which
///   try of it;
/// - [cancelled] and [whenCancelled], which say when to stop.
///
/// The work receives it and reads what it needs.
///
/// ```dart
/// @cron
/// CronClient nightlySweep(CronClientBuilder c) => c
///   ..schedule(Schedule.daily(const [TimeOfDay.midnight]))
///   ..run((run) async {
///     for (final batch in await orphans.batches()) {
///       if (run.cancelled) return;                              // timeout or shutdown
///       await Database.files.unscoped(run.system).delete(batch); // past the owner filter
///     }
///   });
/// ```
///
/// A test builds one to call the work of a cron directly, without a loop:
///
/// ```dart
/// await sweep(CronRun(system: System.trusted('test'), occurrence: DateTime.utc(2026, 10, 1)));
/// ```
final class CronRun {
  /// The [attempt]th try of [occurrence], run under [system].
  ///
  /// The loop builds it for each try; a test builds one to call the work of a
  /// cron directly.
  CronRun({required this.system, required this.occurrence, this.attempt = 1});

  /// The proof that this work serves no account, named `cron:<name>` after its
  /// cron.
  ///
  /// A table owned by accounts refuses to be read or written without a caller;
  /// the work passes this proof to step past the owner filter, and every such
  /// step is logged with its origin:
  ///
  /// ```dart
  /// await Database.orders.unscoped(run.system).where((o) => o.status.eq('stale')).delete();
  /// ```
  final System system;

  /// The instant this occurrence was scheduled for, in UTC, before any jitter.
  ///
  /// Every instance names the same instant for the same occurrence, and every
  /// try of it carries the same, so it is the right key for what the work
  /// writes: the clock of the instance that runs it would differ from one try
  /// to the next, and a retried try would write a second row.
  ///
  /// ```dart
  /// await reports.upsert(Report(day: run.occurrence, total: total)); // one row per occurrence
  /// ```
  ///
  /// A cron run by `CronCapability.trigger` gets the instant of the call.
  final DateTime occurrence;

  /// How many times this occurrence has been tried, this one included, starting
  /// at one.
  ///
  /// A work that retries through `CronClient.retry` can read it to resume rather than
  /// start over, or to log which try failed.
  final int attempt;

  /// Completed once this work is asked to stop.
  final Completer<void> _cancelled = Completer<void>();

  /// Whether this work is asked to stop, because its timeout passed or the
  /// server is stopping.
  ///
  /// Dart cannot interrupt a function, so the work reads this between two steps
  /// and returns; work that never reads it runs to its end, its try already
  /// told as timed out, and holds the running lease and its slot all that
  /// time, which skips the occurrences of its cron meanwhile. A long work
  /// checks it at each batch:
  ///
  /// ```dart
  /// for (final page in pages) {
  ///   if (run.cancelled) return;
  ///   await process(page);
  /// }
  /// ```
  bool get cancelled => _cancelled.isCompleted;

  /// A future that completes once this work is asked to stop, for work that
  /// waits on something else and races the two.
  ///
  /// ```dart
  /// await Future.any([upload.done, run.whenCancelled]);
  /// if (run.cancelled) await upload.abort();
  /// ```
  Future<void> get whenCancelled => _cancelled.future;

  /// Asks this work to stop; a second call does nothing.
  ///
  /// The loop calls it when the timeout of the try passes or when the server
  /// stops; the work learns it through [cancelled] and [whenCancelled].
  @internal
  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }
}
