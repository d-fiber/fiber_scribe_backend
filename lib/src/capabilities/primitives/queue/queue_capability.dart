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
import 'package:scribe/src/capabilities/primitives/queue/addressing/queue_url.dart';
import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/brokers/pubsub_broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/brokers/sqs_broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/brokers/valkey_broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_client.dart';
import 'package:scribe/src/capabilities/primitives/queue/runtime/queue_runtime.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/outbox/queue_migrations.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/outgoing_job.dart';
import 'package:scribe/src/capabilities/primitives/queue/testing/pushed_jobs.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/migrations.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The queues of the server: the broker they run on, the way out of their
/// jobs, and their consumers.
///
/// A declared [QueueClient] is a value in a file, read lazily by Dart. The
/// server needs one place that opens the broker named by `QUEUE_URL`,
/// declares every queue there before accepting a request, starts and stops
/// the consumers with the process, and lets the code that pushes reach the
/// broker without holding it.
///
/// [open] binds the queues of the project to the broker, [send] and
/// [cancel] serve `QueueClient.push` and `QueueClient.cancel`, [status] and [drain]
/// look at and empty the queues, and [fake] keeps pushed jobs for the tests
/// of a project. The consumers, the publisher of delayed jobs and the relay
/// of the outbox run from [start] to [close], and [close] hands back what
/// they had not started.
///
/// A project writes none of the opening: the generated server gives [open]
/// every [QueueClient] the project declares with `@queue`, on `QUEUE_URL`,
/// once Valkey and Postgres are open, calls [start] once the migrations
/// ran, and `closeOnSignal` calls [close] on `SIGTERM`. A route reaches
/// [status] through the class `Queue` of the project's `lib/gen/capabilities/queue.dart`,
/// and a test reaches [fake] and [drain] through the classes of its
/// `test/gen/`.
///
/// ```dart
/// await QueueCapability.open(
///   environment.get<String>('QUEUE_URL'),
///   queues: [Queue.welcomeEmails],
/// );
/// await DatabaseCapability.migrate();
/// QueueCapability.start();
/// ```
abstract final class QueueCapability {
  /// The queues open on their broker, from [open] until [reset].
  static QueueRuntime? _runtime;

  /// The jobs [fake] keeps, or `null` when it is off.
  static PushedJobs? _pushed;

  /// Opens the broker at [url], for [queues].
  ///
  /// Each queue and its dead-letter queue is declared at the broker, which
  /// checks that the broker answers before the server accepts anything.
  /// Delayed jobs, retries and debounced jobs wait in `__queue_delayed__`,
  /// so that they leave with a dump of the database: the generated server
  /// always opens Postgres first, and migrates once the queues are open.
  /// The unique gates take their keys in the Valkey of scribe, so
  /// `Valkey.open` comes first too.
  ///
  /// Throws a [ConfigurationError] when [url] is not usable, a
  /// [DuplicateDeclarationError] when two queues share a name, and an
  /// [UnregisteredModelError] when the model of a queue is not registered.
  static Future<void> open(
    String url, {
    required List<QueueClient<JsonModel>> queues,
  }) {
    final parsed = QueueUrl.parse(url);
    return openWith(
      brokerFor(parsed),
      queues: queues,
      prefix: parsed.prefix,
      durable: true,
    );
  }

  /// Opens [queues] on [broker], which tests pass directly, with the keys
  /// of Valkey under [prefix], the jobs that wait for their time in
  /// Postgres when [durable] and in Valkey otherwise.
  ///
  /// It does what [open] does once the broker is built: checks the queues,
  /// seals their settings, declares them and their dead-letter queues, and
  /// registers the migrations of the outbox and the delayed jobs once per
  /// process, since tests open the queues again and again. [prefix] is the
  /// `prefix` of `QUEUE_URL`, which [open] passes: the jobs parked in
  /// Valkey and the unique keys of another prefix on the same Valkey are
  /// never seen (`QueueKeys`). An open that throws leaves the queues opened
  /// before it in place.
  ///
  /// [open] is always [durable], since a server always has a database. A
  /// test without a database leaves it false, and its delayed jobs wait in
  /// Valkey, where a Valkey that restarts empty loses them; a test with a
  /// database sets it, then runs `DatabaseCapability.migrate()`, which
  /// creates the table.
  ///
  /// ```dart
  /// await QueueCapability.openWith(MemoryBroker(), queues: [Queue.welcomeEmails]);
  /// await QueueCapability.openWith(broker, queues: queues, durable: true);
  /// ```
  static Future<void> openWith(
    Broker broker, {
    required List<QueueClient<JsonModel>> queues,
    String prefix = '',
    bool durable = false,
  }) async {
    _runtime = await QueueRuntime.open(
      broker,
      queues,
      prefix: prefix,
      durable: durable,
    );
    registerMigrations();
  }

  /// Registers the migrations of the outbox and of the delayed jobs kept
  /// in Postgres under the owner `queue`, once.
  ///
  /// [openWith] calls it once the broker answered, and so does the
  /// database program of `scribe_cli`, which shows and applies the
  /// migrations of a server without reaching a broker. A second call does
  /// nothing.
  ///
  /// ```dart
  /// QueueCapability.registerMigrations();
  /// ```
  static void registerMigrations() {
    if (Migrations.registered.containsKey('queue')) return;
    Migrations.register('queue', queueMigrations);
  }

  /// The broker [url] names: Valkey on a server of its own, Pub/Sub on
  /// Google Cloud, SQS on AWS.
  static Broker brokerFor(QueueUrl url) => switch (url) {
    ValkeyQueueUrl(:final valkey, :final prefix) => ValkeyBroker(
      valkey,
      prefix: prefix,
    ),
    PubSubQueueUrl() => PubSubBroker(url),
    SqsQueueUrl() => SqsBroker(url),
  };

  /// The broker, once opened, for the code of the package that reaches it
  /// directly, like the dead-letter queue.
  ///
  /// Throws a [BindingError] before [open].
  static Broker get broker =>
      _runtime?.broker ?? (throw BindingError('queue', 'QueueCapability.open'));

  /// How many messages wait in each queue, `null` where the broker cannot
  /// tell, for a `Service` route of the project; empty before [open].
  ///
  /// ```dart
  /// final waiting = await QueueCapability.status(); // {'welcome-emails': 3, ...}
  /// ```
  static Future<Map<String, int?>> status() async =>
      await _runtime?.status() ?? {};

  /// Runs every queue until it is empty, delayed jobs that are due
  /// included, and answers how many messages were handled; zero before
  /// [open].
  ///
  /// For tests and debugging: the consumers do the same on their own once
  /// started. It relays the outbox only when this process wrote to it, so a
  /// test that never opens a transaction needs no database. It stops after
  /// a thousand rounds, so a handler that pushes for ever does not hang a
  /// test.
  ///
  /// ```dart
  /// await Queue.welcomeEmails.push(email);
  /// expect(await QueueCapability.drain(), 1);
  /// ```
  static Future<int> drain() async => await _runtime?.drain() ?? 0;

  /// Sends [jobs] to [queue], at once or after [delay].
  ///
  /// Inside a transaction they go to the outbox, published once it
  /// commits; outside, each passes its gate and is published or parked,
  /// sixteen at a time.
  ///
  /// Throws a [BindingError] when [queue] is not the one given to [open]
  /// under its name.
  @internal
  static Future<void> send(
    QueueClient<JsonModel> queue,
    List<OutgoingJob> jobs,
    Duration delay,
  ) => _opened(queue).send(queue, jobs, delay);

  /// Cancels the job [id] of [queue] while it waits in the outbox or among
  /// the delayed jobs, and answers whether it did; `QueueClient.cancel` calls it.
  ///
  /// Throws a [BindingError] when [queue] is not the one given to [open]
  /// under its name.
  @internal
  static Future<bool> cancel(QueueClient<JsonModel> queue, String id) =>
      _opened(queue).cancel(queue, id);

  /// The runtime [queue] is pushed through.
  ///
  /// Throws a [BindingError] before [open]; the runtime throws the same
  /// when [queue] is not one it opened.
  static QueueRuntime _opened(QueueClient<JsonModel> queue) =>
      _runtime ?? (throw QueueRuntime.unopened(queue));

  /// Keeps every job pushed from now on instead of sending it, and answers
  /// where they are kept.
  ///
  /// The queues need not be open, and no broker, Valkey or database is
  /// called; [reset] turns it off.
  ///
  /// ```dart
  /// final pushed = QueueCapability.fake();
  /// await signUp(account);
  /// expect(pushed.of(Queue.welcomeEmails), hasLength(1));
  /// ```
  @visibleForTesting
  static PushedJobs fake() => _pushed = PushedJobs();

  /// The jobs [fake] keeps, or `null` when it is off; `QueueClient.push` reads
  /// it to choose between keeping and sending.
  @internal
  static PushedJobs? get pushed => _pushed;

  /// Starts the consumers, the delayed jobs and the outbox relay; nothing
  /// before [open].
  ///
  /// The generated server calls it once the migrations ran, since the
  /// outbox is a table they create, and never in a test, which runs the
  /// queues by [drain] instead.
  static void start() => _runtime?.start();

  /// Stops the consumers, the delayed jobs and the outbox relay, waiting
  /// for the jobs that run, then closes the broker; nothing before [open].
  ///
  /// `closeOnSignal` calls it on `SIGTERM`, after the HTTP connections and
  /// before Postgres and Valkey, which a running job may still write.
  static Future<void> close() async => _runtime?.stop();

  /// Stops the consumers and the loops, closes the broker, forgets the
  /// queues, and turns [fake] off, for tests.
  ///
  /// ```dart
  /// tearDown(QueueCapability.reset);
  /// ```
  @visibleForTesting
  static Future<void> reset() async {
    _pushed = null;
    await _runtime?.stop();
    _runtime = null;
  }
}
