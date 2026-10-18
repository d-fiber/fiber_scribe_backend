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

/// What the fleet knows of a cron: when it fires next, how its last try went,
/// when it last succeeded, and whether it is paused or late.
///
/// A cron runs on whichever instance wins its lock, often at night, and
/// its log is spread across instances. A state answers "is this cron fine?" in
/// one read, for a dashboard, an admin route, or an outside monitor that must
/// notice a fleet that stopped running its crons, which nothing inside the
/// fleet can notice.
///
/// It holds the last try (its occurrence, number, status, start, end, duration
/// and the type of its error), the last success, which a later failure does not
/// erase, the pause, and [overdue]. It lives in Valkey, written by whichever
/// instance ran the try, and is lost with Valkey when the server changes target:
/// it is there to watch the crons, not to decide anything.
///
/// `CronCapability.states()` reads it for every cron in one round trip. A project
/// exposes it on a service route that a monitor polls:
///
/// ```dart
/// class CronHealth extends Get<void> {
///   @override
///   AllowedCaller get caller => AllowedCaller.service;
///
///   @override
///   Future<Result> call(RequestContext<void> context) async {
///     final states = await CronCapability.states();
///     final unwell = states.any((s) => s.overdue || s.lastStatus == CronStatus.failed);
///     return Ok(
///       [for (final state in states) state.toJson()],
///       status: unwell ? 503 : 200,
///     );
///   }
/// }
/// ```
@immutable
final class CronState {
  /// The state of the cron [name], firing next at [next].
  ///
  /// The loop builds it from what Valkey holds; a test builds one to check a
  /// route that shows it.
  const CronState({
    required this.name,
    required this.next,
    this.paused = false,
    this.overdue = false,
    this.lastOccurrence,
    this.lastAttempt,
    this.lastStatus,
    this.lastStartedAt,
    this.lastFinishedAt,
    this.lastDuration,
    this.lastError,
    this.lastSucceededAt,
  });

  /// The name of the cron, as declared.
  final String name;

  /// The next occurrence this instance knows, in UTC, before any jitter.
  final DateTime next;

  /// Whether the cron is paused across the fleet by `CronCapability.pause`, its
  /// occurrences skipped until `CronCapability.resume`.
  final bool paused;

  /// Whether the occurrence after the last try recorded should have started
  /// more than two minutes ago (`ScheduledCron.lateAfter`): no instance ran it,
  /// or every one skipped it because the previous one still ran.
  ///
  /// It is the signal a monitor watches for: what did not happen calls no
  /// callback, so it can only be read. It is false while the cron is paused, and
  /// before any try is recorded, when nothing says whether one is late.
  final bool overdue;

  /// The occurrence the last try ran, in UTC, or null when none is recorded.
  final DateTime? lastOccurrence;

  /// The number of the last try within its occurrence, starting at one.
  final int? lastAttempt;

  /// How the last try ended, or [CronStatus.running] while it runs.
  final CronStatus? lastStatus;

  /// When the last try started, on the clock of the instance that ran it.
  final DateTime? lastStartedAt;

  /// When the last try ended, null while it runs.
  final DateTime? lastFinishedAt;

  /// How long the last try ran, null while it runs.
  final Duration? lastDuration;

  /// The type of what the last try threw, such as `StateError`, or null.
  ///
  /// Only the type is kept: a message may carry a secret, a token or an
  /// address, and this state is made to be shown. The full error is in the log
  /// of the instance that ran the try.
  final String? lastError;

  /// When a try last succeeded, which a later failure does not erase: a cron
  /// failing since Tuesday shows it here.
  final DateTime? lastSucceededAt;

  /// This state as JSON, with snake_case keys and ISO 8601 instants, for a
  /// route that shows it.
  ///
  /// ```dart
  /// {'name': 'auth-sweep', 'next': '2026-10-01T10:00:00.000Z', 'paused': false,
  ///  'overdue': false, 'last_status': 'succeeded', 'last_duration_ms': 412, ...}
  /// ```
  Map<String, Object?> toJson() => {
    'name': name,
    'next': next.toIso8601String(),
    'paused': paused,
    'overdue': overdue,
    'last_occurrence': lastOccurrence?.toIso8601String(),
    'last_attempt': lastAttempt,
    'last_status': lastStatus?.name,
    'last_started_at': lastStartedAt?.toIso8601String(),
    'last_finished_at': lastFinishedAt?.toIso8601String(),
    'last_duration_ms': lastDuration?.inMilliseconds,
    'last_error': lastError,
    'last_succeeded_at': lastSucceededAt?.toIso8601String(),
  };
}
