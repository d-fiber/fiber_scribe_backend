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
import 'package:scribe/src/capabilities/primitives/cron/cron_client.dart';
import 'package:scribe/src/capabilities/primitives/cron/cron_event.dart';
import 'package:scribe/src/capabilities/primitives/cron/report/callback_observer.dart';
import 'package:scribe/src/capabilities/primitives/cron/scheduler/scheduler.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/cache_state_store.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/cron_migrations.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/cron_state.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/postgres_state_store.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/state_store.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/migrations.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The logger of the crons, whose lines carry the scope `cron`.
const Logger _log = Logger('cron');

/// The crons of the server, run by one loop on each instance, and the way to
/// pilot them.
///
/// A project declares its crons, then needs one place that starts them with
/// the server, stops them with it, and lets an admin route pause, resume,
/// trigger or watch them across the fleet.
///
/// [open] builds the loop, [start] and [close] run it, [onStarted],
/// [onSucceeded], [onFailed] and [onSkipped] hear its tries, and the other
/// methods act on the crons of the fleet, through the store of their state.
///
/// A project writes none of the first three: the generated server gives
/// [open] every cron the project declares with `@cron`, once Valkey and the
/// cache are open, since the locks live in the store of the cache, starts
/// the loop once the migrations ran, and `closeOnSignal` stops it on
/// `SIGTERM`:
///
/// ```dart
/// CronCapability.open(crons: [Cron.cleanup, Cron.dailyDigest], durable: true);
/// await DatabaseCapability.migrate();
/// CronCapability.start();
/// ```
///
/// Then it pilots them from an admin route it writes and protects, through
/// the class `Cron` of its `lib/gen/capabilities/cron.dart`, which forwards here:
///
/// ```dart
/// await Cron.pause(Cron.dailyDigest);               // every instance skips it
/// await Cron.resume(Cron.dailyDigest);              // from its next occurrence
/// final ran = await Cron.trigger(Cron.dailyDigest); // now, on this instance
/// final states = await Cron.states();               // for a dashboard or a monitor
/// final cron = Cron.find('daily-digest');           // from a name in a path
/// ```
///
/// And it hears the tries of every cron from `init`, in `main.dart`:
///
/// ```dart
/// CronCapability.onFailed((event) async => alerts.send('${event.cron} failed'));
/// ```
abstract final class CronCapability {
  /// The loop of this instance, null until [open].
  static Scheduler? _scheduler;

  /// Runs [callback] each time a try of a cron starts, with the status
  /// `running`.
  ///
  /// The callbacks of [onStarted], [onSucceeded], [onFailed] and [onSkipped]
  /// run in this process, on the instance that ran or skipped the try, right
  /// after the log line and the state of the try are written, and never
  /// through a queue: a reaction that must survive a restart or be retried
  /// pushes the event to a queue of the project. Several may be given; they
  /// run one after the other, in the order they were given, each awaited. One
  /// that throws is logged as `callback failed` and the next one runs: a
  /// callback never stops nor fails a cron. They are given once, from `init`,
  /// and may be given before [open].
  ///
  /// ```dart
  /// CronCapability.onStarted((event) async => metrics.count('cron.${event.cron}'));
  /// ```
  static void onStarted(Future<void> Function(CronEvent event) callback) =>
      CallbackObserver.started.add(callback);

  /// Runs [callback] each time a try of a cron returns, with its duration.
  ///
  /// It runs as [onStarted] says.
  ///
  /// ```dart
  /// CronCapability.onSucceeded((event) async => metrics.time(event.cron, event.duration!));
  /// ```
  static void onSucceeded(Future<void> Function(CronEvent event) callback) =>
      CallbackObserver.succeeded.add(callback);

  /// Runs [callback] each time an occurrence of a cron fails for good: its
  /// last try threw, or timed out.
  ///
  /// A try that is retried calls nothing, so a callback hears a failure
  /// once, with the type of the error and never its message. It runs as
  /// [onStarted] says, before the reaction the cron gives to
  /// `CronClient.onFailure`.
  ///
  /// ```dart
  /// CronCapability.onFailed((event) async => alerts.send('${event.cron} failed (${event.error})'));
  /// ```
  static void onFailed(Future<void> Function(CronEvent event) callback) =>
      CallbackObserver.failed.add(callback);

  /// Runs [callback] each time an occurrence of a cron does not run, for the
  /// reason in `CronEvent.skip`.
  ///
  /// It runs as [onStarted] says.
  ///
  /// ```dart
  /// CronCapability.onSkipped((event) async {
  ///   if (event.skip == CronSkip.lockFailed) metrics.count('cron.valkey-down');
  /// });
  /// ```
  static void onSkipped(Future<void> Function(CronEvent event) callback) =>
      CallbackObserver.skipped.add(callback);

  /// Forgets every callback given to [onStarted], [onSucceeded], [onFailed]
  /// and [onSkipped], for tests; the loop is closed by [close].
  @visibleForTesting
  static void reset() => CallbackObserver.clear();

  /// The state of each cron, as the fleet last wrote it: next occurrence, last
  /// try, last success, pause, and whether it is overdue.
  ///
  /// A cron whose stored state cannot be decoded reads as one that never ran,
  /// logged as `state not read`, and the others are read all the same.
  ///
  /// ```dart
  /// final late = (await CronCapability.states()).where((state) => state.overdue);
  /// ```
  ///
  /// Throws a [StateError] before [open].
  static Future<List<CronState>> states() => _open.states();

  /// Pauses [cron] across the fleet: its occurrences are skipped until
  /// [resume], and the work running goes on.
  ///
  /// Use it to stop a cron that misbehaves without deploying; the pause holds
  /// across restarts, and with [open] durable it moves with a dump of the
  /// database. The cron is named by its
  /// object, so a misspelled cron does not compile:
  ///
  /// ```dart
  /// await CronCapability.pause(digest);
  /// ```
  ///
  /// Throws an [ArgumentError] for a cron not given to [open], and a
  /// [StateError] before [open].
  static Future<void> pause(CronClient cron) => _open.pause(cron);

  /// Resumes [cron] across the fleet, from its next occurrence; the
  /// occurrences skipped meanwhile are not caught up.
  ///
  /// Throws an [ArgumentError] for a cron not given to [open], and a
  /// [StateError] before [open].
  static Future<void> resume(CronClient cron) => _open.resume(cron);

  /// Runs [cron] now, on this instance, paused or not, and answers once it
  /// ends whether it ran: it does not while the previous occurrence still
  /// runs.
  ///
  /// Use it to rerun a failed nightly task by hand, or to test a cron in
  /// staging without waiting for its hour.
  ///
  /// ```dart
  /// final ran = await CronCapability.trigger(digest);
  /// ```
  ///
  /// Throws an [ArgumentError] for a cron not given to [open], and a
  /// [StateError] before [open].
  static Future<bool> trigger(CronClient cron) => _open.trigger(cron);

  /// The cron named [name], or null when none has it.
  ///
  /// It is the only place a cron is reached by its name, for an admin route
  /// that receives the name in its path; the null makes the route answer an
  /// unknown name instead of failing.
  ///
  /// ```dart
  /// final cron = CronCapability.find(name);
  /// if (cron == null) return Response(statusCode: HttpStatus.notFound);
  /// await CronCapability.pause(cron);
  /// ```
  ///
  /// Throws a [StateError] before [open].
  static CronClient? find(String name) => _open.find(name);

  /// The loop of this instance.
  ///
  /// Throws a [StateError] before [open].
  static Scheduler get _open =>
      _scheduler ?? (throw StateError('CronCapability.open has not run.'));

  /// Opens the loop for [crons], running at most [concurrency] tries at once on
  /// this instance, without starting it, keeping the pauses and the last
  /// tries in Postgres when [durable] and in the store of the cache
  /// otherwise.
  ///
  /// A pause and the last run of a cron must move with the data, so a
  /// server, which always has a database, opens its crons [durable]: the
  /// migration of `__cron_state__` is registered under `cron`, once per
  /// process, for the `DatabaseCapability.migrate()` that follows. A test
  /// without a database leaves it false, and its pauses live in the cache,
  /// in memory under `CacheTesting.useMemory`. The locks live in the store
  /// of the cache either way.
  ///
  /// It also registers [CronEvent] with `Models`, so that a callback can push
  /// it to a queue of the project, which reads it back.
  ///
  /// ```dart
  /// CronCapability.open(crons: [Cron.purgeDone]);                // a test
  /// CronCapability.open(crons: crons, durable: true);            // a server
  /// ```
  ///
  /// Throws a `DuplicateDeclarationError` when two crons share a name, a
  /// [StateError] for a cron without a schedule or a work, and an
  /// [ArgumentError] for a [concurrency] under one.
  static void open({
    required List<CronClient> crons,
    int concurrency = 20,
    bool durable = false,
  }) {
    for (final cron in crons) {
      cron.requireDeclared();
    }
    Models.register<CronEvent>(CronEvent.fromJson);
    _scheduler = Scheduler(crons, concurrency: concurrency);
    if (durable) registerMigrations();
    StateStore.current = durable
        ? const PostgresStateStore()
        : const CacheStateStore();
    _log.info('opened', fields: {'crons': crons.length, 'durable': durable});
  }

  /// Registers the migration of `__cron_state__`, where the pauses and the
  /// last runs of durable crons live, under the owner `cron`, once.
  ///
  /// [open] calls it when durable, and so does the database program of
  /// `scribe_cli`, which shows and applies the migrations of a server without
  /// starting a scheduler. A second call does nothing.
  ///
  /// ```dart
  /// CronCapability.registerMigrations();
  /// ```
  static void registerMigrations() {
    if (Migrations.registered.containsKey('cron')) return;
    Migrations.register('cron', cronMigrations);
  }

  /// Starts the loop of this instance; nothing before [open].
  ///
  /// The generated server calls it once the migrations ran and the queues
  /// started, since a cron may write the database or push a job.
  static void start() => _scheduler?.start();

  /// Stops the loop of this instance, letting the tries that run end within
  /// their lease; nothing before [open].
  ///
  /// `closeOnSignal` calls it on `SIGTERM`, before the queues, which a try
  /// may still push to.
  static Future<void> close() async => _scheduler?.stop();
}
