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
import 'package:scribe/src/capabilities/primitives/cron/run/cron_retry.dart';
import 'package:scribe/src/capabilities/primitives/cron/run/cron_run.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/jitter.dart';
import 'package:scribe/src/capabilities/primitives/cron/schedule/schedule.dart';
import 'package:scribe/src/capabilities/shared/declaration_seal.dart';
import 'package:scribe/src/capabilities/shared/name_rule.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// A task that runs on a schedule, once per occurrence across the fleet.
///
/// A server needs periodic work, such as cleaning expired tokens, sending a
/// digest every morning, or closing the month on its last day. Run naively on
/// each instance, that work would run once per instance; run on a single
/// "leader", it would stop with that instance. A `CronClient` runs on every
/// instance, and the locks in Valkey give each occurrence to exactly one of
/// them.
///
/// It holds a name, and the schedule, the work and the settings its
/// [CronClientBuilder] was given by cascade.
///
/// A cron only runs once it is given to `CronCapability.open`, which the
/// generated server does for every cron the project declares. Its settings are
/// refused once `CronCapability.open` has read it, since the loop would not
/// read them again. There is no request when it runs, hence no caller: the
/// [CronRun] its work receives carries the `System` that lets it read and write
/// an owned table past its owner filter,
/// `Database.orders.unscoped(run.system)`. An occurrence missed while no
/// instance ran is caught up only within the window of
/// [CronClientBuilder.catchUp]; work that must never be missed is a queue job,
/// pushed by a cron and recorded in the database.
///
/// A project declares it as a top-level function annotated `@cron`, whose
/// name, in kebab case, names the cron, and which configures a
/// [CronClientBuilder] by cascade: the generator of `scribe_cli` writes
/// `Cron.dailyDigest` in `lib/gen/capabilities/cron.dart`, typed by the
/// return of the function, and the generated server gives it to
/// `CronCapability.open`.
///
/// ```dart
/// @cron
/// CronClient cleanupExpiredTokens(CronClientBuilder c) => c
///   ..schedule(Schedule.every(const Duration(minutes: 30)))
///   ..run((run) => Database.tokens.unscoped(run.system).where((o) => o.expiresAt.lt(Clock.now())).delete());
///
/// @cron
/// CronClient dailyDigest(CronClientBuilder c) => c
///   ..schedule(Schedule.weekdays(const TimeOfDay(8), zone: TimeZone.europeParis))
///   ..run(sendDigest)
///   ..timeout(const Duration(minutes: 30))
///   ..retry(3)
///   ..catchUp(const Duration(minutes: 15))
///   ..jitter(const Duration(seconds: 30))
///   ..onFailure((failure) async => alerts.send('digest failed: ${failure.error}'));
/// ```
final class CronClient {
  /// A task named [name], which only [CronClientBuilder.new] builds.
  ///
  /// Throws an [ArgumentError] for a name that is not 3 to 63 lowercase
  /// letters, digits or dashes starting with a letter: the name is the key of
  /// the locks in Valkey.
  CronClient._(String name) : name = _name.check(name);

  /// The rule of a name: 3 to 63 lowercase letters, digits or dashes,
  /// starting with a letter.
  static const NameRule _name = NameRule(min: 3, max: 63);

  /// The name of this task, unique in the project, and part of its locks and
  /// its state in Valkey.
  ///
  /// It must stay the same from one version to the next: a renamed cron starts
  /// over with no state, and its old locks are left to expire.
  final String name;

  /// When this task fires, given to [CronClientBuilder.schedule], or null until
  /// then.
  Schedule? _schedule;

  /// The work of one occurrence, given the [CronRun] of its try, or null
  /// until [CronClientBuilder.run] gives it.
  Future<void> Function(CronRun run)? _work;

  /// When this task fires, as [CronClientBuilder.schedule] gave it.
  ///
  /// Throws a [StateError] for a cron without a schedule, which
  /// `CronCapability.open` checks before the loop reads it.
  @internal
  Schedule get scheduled => _schedule ?? (throw _missing('schedule'));

  /// Throws a [StateError] unless [CronClientBuilder.schedule] and
  /// [CronClientBuilder.run] were given, so that a cron declared without them
  /// fails when the crons open rather than at its first occurrence.
  @internal
  void requireDeclared() {
    if (_schedule == null) throw _missing('schedule');
    if (_work == null) throw _missing('run');
  }

  /// The error of a cron read without the setting [method] gives, which
  /// names the method to call.
  StateError _missing(String method) => StateError(
    'The cron $name has no $method: give it one with ..$method(...).',
  );

  /// The timeout given to [CronClientBuilder.timeout], or null for
  /// [defaultTimeout].
  Duration? _timeout;

  /// The policy given by [CronClientBuilder.retry], or null when a failure is
  /// not retried.
  CronRetry? _retry;

  /// The window given to [CronClientBuilder.catchUp], or null when nothing is
  /// caught up.
  Duration? _catchUp;

  /// The jitter given to [CronClientBuilder.jitter], or null when occurrences
  /// start on time.
  Jitter? _jitter;

  /// The reaction given to [CronClientBuilder.onFailure], or null.
  Future<void> Function(CronEvent failure)? _onFailure;

  /// The guard that refuses a setting given twice, or after
  /// `CronCapability.open` read this cron.
  late final DeclarationSeal _seal = DeclarationSeal(
    'cron',
    name,
    sealed: 'is already open',
    until: 'CronCapability.open',
  );

  /// The timeout of one try when [CronClientBuilder.timeout] is not called: ten
  /// minutes.
  static const Duration defaultTimeout = Duration(minutes: 10);

  /// Runs the reaction given to [CronClientBuilder.onFailure], if any, to
  /// [failure].
  @internal
  Future<void> failed(CronEvent failure) async => _onFailure?.call(failure);

  /// How far back an instance that starts looks for an occurrence no one ran,
  /// zero without [CronClientBuilder.catchUp].
  @internal
  Duration get catchUpWindow => _catchUp ?? Duration.zero;

  /// The instant [occurrence] starts at: itself, or later by its
  /// [CronClientBuilder.jitter].
  @internal
  DateTime startOf(DateTime occurrence) =>
      _jitter?.startOf(name, occurrence, scheduled.next(occurrence)) ??
      occurrence;

  /// The longest one try is waited for: the one given to
  /// [CronClientBuilder.timeout], or [defaultTimeout].
  @internal
  Duration get timeLimit => _timeout ?? defaultTimeout;

  /// How a failed occurrence is tried again, null without
  /// [CronClientBuilder.retry].
  @internal
  CronRetry? get retryPolicy => _retry;

  /// Runs the work of one try, given its [CronClientBuilder.run].
  @internal
  Future<void> work(CronRun run) => (_work ?? (throw _missing('run')))(run);

  /// Refuses any setting written from now on, which the loop would not read.
  @internal
  void seal() => _seal.seal();
}

/// The settings of a cron, which its declaration writes by cascade before
/// `CronCapability.open` reads them: the schedule and the work, both
/// required, then the timeout, the retries, the catch-up, the jitter and
/// the reaction to a failure.
///
/// When a task runs and what it does belong to its declaration, written
/// once where the cron is named, not to the route that triggers it or reads
/// its state: a schedule changed at run time would not reach the loop that
/// already read it, nor the other instances. The declaring function
/// receives this builder and returns it as the [CronClient] it is, so the
/// member the generator writes, typed by that return, is what
/// `CronCapability.pause`, `CronCapability.resume` and
/// `CronCapability.trigger` take, and offers
/// none of the settings.
///
/// The generated code builds it with the name only; each setting is given
/// at most once, and refused once `CronCapability.open` has read the cron.
///
/// | Setting | Default | Does |
/// | --- | --- | --- |
/// | [timeout] | 10 minutes | how long a try is waited for before it is asked to stop |
/// | [retry] | none | tries a failed occurrence again, up to 10 times |
/// | [catchUp] | none | runs, at start, the occurrence the whole fleet missed |
/// | [jitter] | none | delays each start, to spread crons that share an instant |
/// | [onFailure] | none | reacts when an occurrence fails for good |
///
/// ```dart
/// @cron
/// CronClient dailyDigest(CronClientBuilder c) => c
///   ..schedule(Schedule.weekdays(const TimeOfDay(8), zone: TimeZone.europeParis))
///   ..run(sendDigest)
///   ..timeout(const Duration(minutes: 30))
///   ..retry(3);
/// ```
final class CronClientBuilder extends CronClient {
  /// The settings of the task named [name], which the generated code
  /// passes.
  ///
  /// Throws an [ArgumentError] for a name that is not 3 to 63 lowercase
  /// letters, digits or dashes starting with a letter: the name is the key
  /// of the locks in Valkey.
  CronClientBuilder(super.name) : super._();

  /// Fires this task at the instants of [schedule]; see [Schedule].
  ///
  /// It is required: `CronCapability.open` refuses a cron without one.
  ///
  /// ```dart
  /// c..schedule(Schedule.daily(const [TimeOfDay(3)]));
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second schedule, and a
  /// [StateError] once the cron is open.
  void schedule(Schedule schedule) {
    _seal.check('schedule', _schedule);
    _schedule = schedule;
  }

  /// Runs [work] at each occurrence, given the [CronRun] of its try.
  ///
  /// It is required: `CronCapability.open` refuses a cron without one. The
  /// work may be a tear-off of a function that takes a [CronRun], or a
  /// closure that ignores it:
  ///
  /// ```dart
  /// c..run((_) => rates.refresh());
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second work, and a
  /// [StateError] once the cron is open.
  void run(Future<void> Function(CronRun run) work) {
    _seal.check('work', _work);
    _work = work;
  }

  /// Waits for one try at most [limit], and holds the occurrence that long
  /// against the next.
  ///
  /// Past [limit], the work is asked to stop through `CronRun.cancelled`, and
  /// the try is told as timed out, never retried. Work that does not read the
  /// cancellation keeps running, and keeps its running lease and its slot
  /// until it ends: the occurrences that come meanwhile are skipped, here and
  /// on every other instance. Work longer than its period is given a longer
  /// [limit].
  ///
  /// ```dart
  /// c
  ///   ..timeout(const Duration(hours: 2));
  /// ```
  ///
  /// Throws an [ArgumentError] for a [limit] that is not positive.
  void timeout(Duration limit) {
    _seal.check('timeout', _timeout);
    if (limit <= Duration.zero) {
      throw ArgumentError.value(limit, 'limit', 'must be positive');
    }
    _timeout = limit;
  }

  /// Tries a failed occurrence again, up to [times] more times.
  ///
  /// Use it for work that fails now and then for a passing reason, a provider
  /// that times out or a deadlock. The tries are spaced by a wait that doubles
  /// from ten seconds, up to five minutes ([CronRetry]), and a try that would
  /// start after the next occurrence is not made. A try that times out is not
  /// retried, since its work may still be running. A retry is planned by the
  /// instance that ran the failed try, and lost if it stops: work that must not
  /// be lost is a queue job.
  ///
  /// ```dart
  /// c
  ///   ..retry(3);
  /// ```
  ///
  /// Throws an [ArgumentError] unless [times] is between 1 and 10.
  void retry(int times) {
    _seal.check('retry', _retry);
    _retry = CronRetry(times);
  }

  /// Runs, when an instance starts, the latest occurrence of the last [window]
  /// that no instance ran.
  ///
  /// Use it for a daily or weekly task that a deployment or an outage at the
  /// wrong minute must not skip: the occurrence the whole fleet missed runs
  /// when the first instance comes back. Its lock tells whether it ran, so an
  /// occurrence another instance ran is not run again. Only the latest one
  /// runs, however many the window holds.
  ///
  /// ```dart
  /// c
  ///   ..catchUp(const Duration(minutes: 30)); // a deploy at 03:00 does not skip a day
  /// ```
  ///
  /// Throws an [ArgumentError] for a [window] that is not positive.
  void catchUp(Duration window) {
    _seal.check('catch-up', _catchUp);
    if (window <= Duration.zero) {
      throw ArgumentError.value(window, 'window', 'must be positive');
    }
    _catchUp = window;
  }

  /// Starts each occurrence up to [max] after its instant, by a delay drawn
  /// from the name of this cron and the instant.
  ///
  /// Use it when several crons share an instant, such as `Schedule.hourly()`,
  /// and would hit the database together. Every instance draws the same delay
  /// for the same occurrence, so the fleet still agrees on it, and two crons
  /// sharing an instant start apart. The delay stays below the time to the next
  /// occurrence.
  ///
  /// ```dart
  /// c
  ///   ..jitter(const Duration(minutes: 5));
  /// ```
  ///
  /// Throws an [ArgumentError] for a [max] that is not positive.
  void jitter(Duration max) {
    _seal.check('jitter', _jitter);
    _jitter = Jitter(max);
  }

  /// Runs [reaction] when an occurrence of this cron fails for good: its last
  /// try threw or timed out.
  ///
  /// Use it for what this cron in particular must undo or signal; an alert
  /// common to every cron is given to `CronCapability.onFailed` instead. It
  /// runs on the instance that ran the try, after the callbacks of
  /// `CronCapability.onFailed`; one that throws is logged. A try that is
  /// retried does not run it.
  ///
  /// ```dart
  /// c
  ///   ..onFailure((failure) async => pager.notify('backup failed: ${failure.error}'));
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] for a second reaction.
  void onFailure(Future<void> Function(CronEvent failure) reaction) {
    _seal.check('failure reaction', _onFailure);
    _onFailure = reaction;
  }
}
