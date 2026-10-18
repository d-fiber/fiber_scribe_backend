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
import 'package:scribe/src/types/models/json_model.dart';

/// Why an occurrence of a cron did not run, as the callbacks of
/// `CronCapability.onSkipped` hear it.
///
/// A skip is often normal (a paused cron, a long run that reached its next
/// occurrence) and sometimes the sign of trouble (Valkey not answering); the
/// reason tells which, so a callback counts the second kind apart.
///
/// ```dart
/// CronCapability.onSkipped((event) async {
///   if (event.skip == CronSkip.lockFailed) metrics.count('cron.valkey-down');
/// });
/// ```
enum CronSkip {
  /// The cron is paused across the fleet by `CronCapability.pause`.
  paused,

  /// Its previous try still runs on this instance.
  runningHere,

  /// Its previous try still runs on another instance.
  runningElsewhere,

  /// Valkey did not answer when its lock was taken; the occurrence is lost.
  lockFailed,

  /// Its retry came after the next occurrence had started, which does the work
  /// instead.
  retryDropped,

  /// Its pause could not be read; the occurrence is lost rather than run
  /// against a pause nobody could check.
  pauseUnread,
}

/// One try of a cron, as its callbacks hear it: which cron, which occurrence
/// and try, how it ended or why it was skipped, and never what it threw beyond
/// its type.
///
/// It is what the four callbacks of `CronCapability` receive, `onStarted`,
/// `onSucceeded`, `onFailed` and `onSkipped`, so a project reacts to its crons,
/// with an alert, a metric or an audit, without touching them. It is a
/// `JsonModel`, registered with `Models` by `CronCapability.open`, so a
/// callback whose work must survive a restart or be retried pushes it as is
/// to a queue of the project.
///
/// [status] is set for a start or an end, [skip] for a skip, [duration] once a
/// try ends, and [error] when it failed. It carries no message and no stack
/// trace: they may carry a secret, and the log keeps them.
///
/// A callback reads it as the event it was given.
///
/// ```dart
/// CronCapability.onFailed((event) async {
///   await Queue.cronAlerts.push(event);
/// });
/// ```
@immutable
final class CronEvent extends JsonModel {
  /// An event about the [attempt]th try of [occurrence] of [cron].
  const CronEvent({
    required this.cron,
    required this.occurrence,
    required this.attempt,
    this.status,
    this.duration,
    this.error,
    this.skip,
  });

  /// The event written in [json], as [toJson] writes it; a queue that carries
  /// it reads it back through it.
  factory CronEvent.fromJson(Map<String, Object?> json) {
    final status = json['status'] as String?;
    final skip = json['skip'] as String?;
    final durationMs = json['duration_ms'] as int?;
    return CronEvent(
      cron: json['cron']! as String,
      occurrence: DateTime.parse(json['occurrence']! as String),
      attempt: json['attempt']! as int,
      status: status == null ? null : CronStatus.values.byName(status),
      duration: durationMs == null ? null : Duration(milliseconds: durationMs),
      error: json['error'] as String?,
      skip: skip == null ? null : CronSkip.values.byName(skip),
    );
  }

  /// The name of the cron.
  final String cron;

  /// The occurrence, in UTC, as `CronRun.occurrence` names it.
  final DateTime occurrence;

  /// The number of the try within its occurrence, starting at one.
  final int attempt;

  /// How the try ended, [CronStatus.running] when it starts, null when it was
  /// skipped.
  final CronStatus? status;

  /// How long the try ran, null until it ends.
  final Duration? duration;

  /// The type of what the try threw, such as `StateError`, null unless it
  /// failed.
  final String? error;

  /// Why the occurrence did not run, null unless it was skipped.
  final CronSkip? skip;

  /// This event as JSON, with snake_case keys, which [CronEvent.fromJson] reads
  /// back.
  @override
  Map<String, Object?> toJson() => {
    'cron': cron,
    'occurrence': occurrence.toIso8601String(),
    'attempt': attempt,
    'status': status?.name,
    'duration_ms': duration?.inMilliseconds,
    'error': error,
    'skip': skip?.name,
  };
}
