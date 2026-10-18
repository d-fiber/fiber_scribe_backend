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

import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/consumer/worker.dart';
import 'package:scribe/src/capabilities/primitives/queue/dead/dead_letters.dart';
import 'package:scribe/src/capabilities/primitives/queue/declaration/job_rate_limit.dart';
import 'package:scribe/src/capabilities/primitives/queue/declaration/job_retry.dart';
import 'package:scribe/src/capabilities/primitives/queue/declaration/queue_handler.dart';
import 'package:scribe/src/capabilities/primitives/queue/declaration/queue_name.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/envelope.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/job_id.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/queue_message.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_capability.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/delayed/delayed_jobs.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/gate/gate_setting.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/gate/job_gate.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/outgoing_job.dart';
import 'package:scribe/src/capabilities/shared/declaration_seal.dart';
import 'package:scribe/src/http/rate_limit/rate_limit.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/models/json_model.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// A queue of jobs of type [T], and the code that runs each of them.
///
/// Work that does not belong in a request, an email, a call to a slow
/// provider, a report, is set aside and run later, on any instance, and run
/// again when it fails. The queue is what the code pushes to and what the
/// consumer reads from, under a name the three brokers all accept, with the
/// rules that decide how its jobs run.
///
/// A name, a handler given by [QueueClientBuilder.handle] or
/// [QueueClientBuilder.handleBatch], and settings written by cascade: how many
/// retries and how long between them, how many handlers at once, how long one
/// may run, a gate that keeps jobs unique or debounces them, and a rate limit.
/// [push] and [pushAll] add jobs and answer their identifiers, [cancel] removes
/// one that still waits, and [deadLetters] works the jobs that died. A job is a
/// model registered in `Models`, by the generated server or by the package that
/// declares it: the queue reads it back by its type, and `QueueCapability.open`
/// refuses a queue whose model is not registered, or that has no handler. A
/// message may be delivered twice, so a handler must be safe to run twice for
/// the same [QueueMessage.id]. There is no request when it runs, hence no
/// caller: the job carries the account it acts for, and writes to the database
/// say `unscoped()`.
///
/// A project declares it as a top-level function annotated `@queue`, whose
/// name, in kebab case, names the queue, and which configures a
/// [QueueClientBuilder] by cascade: the generator of `scribe_cli` writes
/// `Queue.welcomeEmails` in `lib/gen/capabilities/queue.dart`, typed by the
/// return of the function, and the generated server opens and consumes it.
///
/// ```dart
/// @queue
/// QueueClient<WelcomeEmail> welcomeEmails(
///   QueueClientBuilder<WelcomeEmail> q,
/// ) => q
///   ..handle((message) => sendWelcome(message.data))
///   ..retries(3)
///   ..timeout(const Duration(minutes: 2));
///
/// await Queue.welcomeEmails.push(WelcomeEmail(accountId: id));
/// await Queue.welcomeEmails.push(reminder, delay: const Duration(hours: 24));
/// ```
final class QueueClient<T extends JsonModel> {
  /// A queue named [name], which only [QueueClientBuilder.new] builds.
  ///
  /// Throws an [ArgumentError] for a name that is not 3 to 58 lowercase
  /// letters, digits or dashes starting with a letter, or that ends with
  /// `-dead` ([QueueName.new]).
  QueueClient._(String name) : name = QueueName(name);

  /// The handler of [QueueClientBuilder.handle] or
  /// [QueueClientBuilder.handleBatch], or `null` while unwritten.
  QueueHandler<T>? _handler;

  /// The retries of [QueueClientBuilder.retries], or `null` while unwritten.
  int? _retries;

  /// The handlers at once of [QueueClientBuilder.concurrency], or `null` while
  /// unwritten.
  int? _concurrency;

  /// The batch size of [QueueClientBuilder.batchSize], or `null` while
  /// unwritten.
  int? _batchSize;

  /// The time limit of [QueueClientBuilder.timeout], or `null` while unwritten.
  Duration? _timeout;

  /// The first and the longest wait of [QueueClientBuilder.backoff], or `null`
  /// while unwritten.
  (Duration, Duration)? _backoff;

  /// The wait chosen by [QueueClientBuilder.retryWhen], or `null` while
  /// unwritten.
  RetryWait? _retryWait;

  /// The gate of [QueueClientBuilder.unique] or [QueueClientBuilder.debounce],
  /// or `null` when jobs leave freely.
  GateSetting<T>? _gate;

  /// The limit of [QueueClientBuilder.rateLimit], or `null` when jobs run at
  /// will.
  JobRateLimit<T>? _rateLimit;

  /// The guard that refuses a setting given twice, or after
  /// `QueueCapability.open` read this queue.
  late final DeclarationSeal _seal = DeclarationSeal(
    'queue',
    name,
    sealed: 'is already open',
    until: 'QueueCapability.open',
  );

  /// Refuses any setting written from now on, which the consumer would not
  /// read.
  @internal
  void seal() => _seal.seal();

  /// The largest message, once encoded: what SQS accepts, the smallest of
  /// the three brokers.
  static const int maxMessageBytes = 256 * 1024;

  /// The longest a handler may run, one hour.
  ///
  /// The consumer extends the visibility of a message while its handler
  /// runs, so the bound is not a broker's: it is how long the Pub/Sub
  /// client libraries keep extending by default, and a job that runs longer
  /// is a batch job, better split in smaller ones that each survive a
  /// deployment.
  static const Duration maxProcessingTimeout = Duration(hours: 1);

  /// What the name of the dead-letter queue adds to the name of its queue.
  static const String deadSuffix = QueueName.deadSuffix;

  /// The name of this queue at the broker, unique in the project.
  final QueueName name;

  /// Throws an [UnregisteredModelError] unless `Models` can read the
  /// model of the jobs back from the JSON its `toJson` wrote, so that a
  /// queue whose model is not registered fails when the queues open rather
  /// than at its first job.
  @internal
  void requireModel() {
    if (!Models.has<T>()) throw UnregisteredModelError(T);
  }

  /// Throws a [StateError] unless [QueueClientBuilder.handle] or
  /// [QueueClientBuilder.handleBatch] gave this queue its handler, so that a
  /// queue declared without one fails when the queues open rather than at its
  /// first job.
  @internal
  void requireHandler() {
    if (_handler == null) throw _missingHandler();
  }

  /// The code that runs the jobs, at the size of [QueueClientBuilder.batchSize]
  /// once it is written.
  ///
  /// Throws a [StateError] when neither [QueueClientBuilder.handle] nor
  /// [QueueClientBuilder.handleBatch] gave one.
  @internal
  QueueHandler<T> get handler {
    final handler = _handler ?? (throw _missingHandler());
    final size = _batchSize;
    return size == null ? handler : handler.resized(size) ?? handler;
  }

  /// The error of a queue read without a handler, which names the two
  /// ways to give one.
  StateError _missingHandler() => StateError(
    'The queue $name has no handler: give it one with ..handle(...) or '
    '..handleBatch(...).',
  );

  /// How the jobs of this queue are tried again after a failure.
  @internal
  JobRetry get retryPolicy => JobRetry(
    retries: _retries ?? 5,
    first: _backoff?.$1 ?? const Duration(seconds: 1),
    max: _backoff?.$2 ?? const Duration(minutes: 5),
    wait: _retryWait,
  );

  /// How many handlers run at once on each instance.
  @internal
  int get maxConcurrency => _concurrency ?? handler.defaultConcurrency;

  /// The longest a handler may run before its attempt counts as failed.
  @internal
  Duration get processingTimeout => _timeout ?? const Duration(minutes: 5);

  /// The limit of [QueueClientBuilder.rateLimit], or `null` when this queue
  /// runs at will.
  @internal
  JobRateLimit<T>? get rateLimitOf => _rateLimit;

  /// The gate [job] passes when it leaves, or `null` when this queue has
  /// none.
  @internal
  JobGate? gateOf(T job) => _gate?.gateOf(job);

  /// The name of the dead-letter queue of this queue.
  QueueName get deadLetterName => name.dead;

  /// Adds [job] to this queue, run after [delay] when one is given, and
  /// answers its identifier.
  ///
  /// The identifier is the [QueueMessage.id] the handler will see, kept
  /// across retries; [cancel] takes it.
  ///
  /// Throws an [ArgumentError] when the encoded job is larger than
  /// [maxMessageBytes], and a [BindingError] when this queue was not given
  /// to `QueueCapability.open`.
  Future<JobId<T>> push(T job, {Duration? delay}) async =>
      (await pushAll([job], delay: delay)).single;

  /// Adds every job of [jobs] to this queue, run after [delay] when one is
  /// given.
  ///
  /// Inside a transaction, the jobs are written to the outbox in one
  /// statement rather than one each, which is what a loop of [push] would
  /// cost; outside, they are published sixteen at a time.
  ///
  /// ```dart
  /// await Database.transaction(() async {
  ///   await reminders.pushAll([for (final id in accountIds) Reminder(id)]);
  /// });
  /// ```
  ///
  /// Answers the identifiers of the jobs, in their order. Throws as [push]
  /// does, before any job is sent. While `QueueCapability.fake` is on, the jobs
  /// are kept by it instead, without the queue being open.
  Future<List<JobId<T>>> pushAll(Iterable<T> jobs, {Duration? delay}) async {
    if (delay != null && !(_gate?.acceptsDelay ?? true)) {
      throw ArgumentError.value(
        delay,
        'delay',
        'is the quiet of the debounce on the queue $name',
      );
    }
    if (QueueCapability.pushed case final pushed?) {
      final ids = <JobId<T>>[];
      for (final job in jobs) {
        final id = JobId<T>.trusted(Identifier.next());
        pushed.record(this, id, job, delay);
        ids.add(id);
      }
      return ids;
    }
    final outgoing = [for (final job in jobs) _outgoing(job)];
    if (outgoing.isNotEmpty) {
      await QueueCapability.send(this, outgoing, delay ?? Duration.zero);
    }
    return [for (final job in outgoing) JobId<T>.trusted(job.id)];
  }

  /// Cancels the job [id] while it still waits: in the outbox for its
  /// transaction to commit, or among the delayed jobs for its delay or its
  /// retry.
  ///
  /// Answers whether a waiting job was removed. A job already handed to the
  /// broker is not reached, and one being published at that moment may
  /// still run: a handler that must not run after a cancel checks the
  /// database, where the reason for the cancel lives.
  ///
  /// ```dart
  /// final id = await reminders.push(reminder, delay: const Duration(days: 1));
  /// // the appointment is cancelled:
  /// await reminders.cancel(id);
  /// ```
  Future<bool> cancel(JobId<T> id) async =>
      QueueCapability.pushed?.cancel(id.value) ??
      await QueueCapability.cancel(this, id.value);

  /// The dead-letter queue of this queue, to read, retry and purge.
  DeadLetters<T> get deadLetters => DeadLetters<T>(this);

  /// [job] ready to leave: its envelope at its first attempt, and its gate.
  ///
  /// Throws an [ArgumentError] when the envelope is larger than
  /// [maxMessageBytes].
  OutgoingJob _outgoing(T job) {
    final id = Identifier.next();
    final body = Envelope(id: id, data: job.toJson(), attempt: 1).encode();
    if (utf8.encode(body).length > maxMessageBytes) {
      throw ArgumentError(
        'A job of $name is larger than ${maxMessageBytes ~/ 1024} KiB once '
        'encoded. Store it in the database and push its identifier.',
      );
    }
    return OutgoingJob(id, body, gateOf(job));
  }

  /// A worker consuming this queue from [broker].
  ///
  /// It is built here, where [T] is the type the queue was declared with,
  /// so that its handler is called with messages of that type even when the
  /// queue is held as a `QueueClient<JsonModel>`.
  @internal
  Worker<T> worker(Broker broker, DelayedJobs delayed) =>
      Worker<T>(this, broker, delayed);

  /// The doubling wait before [attempt] is tried again, without what
  /// [QueueClientBuilder.retryWhen] may choose.
  ///
  /// It doubles from the first wait of [QueueClientBuilder.backoff] up to its
  /// maximum, and a random part of at most half of it is taken off, so that
  /// jobs failing together do not all come back together.
  Duration retryDelay(int attempt) => retryPolicy.delayFor(attempt);
}

/// The settings of a queue, which its declaration writes by cascade before
/// `QueueCapability.open` reads them: the handler, the retries, the
/// handlers at once, the time limit, a gate and a rate limit.
///
/// How a job runs belongs to the declaration of its queue, written once
/// where the queue is named, not to the route that pushes a job: a route
/// that gave the queue a second handler, or changed its retries, would
/// change them for the whole fleet, or be ignored once the consumer runs.
/// The declaring function receives this builder and returns it as the
/// [QueueClient] it is, so the member the generator writes, typed by that
/// return, pushes and cancels jobs and offers none of the settings.
///
/// The generated code builds it with the name only; the function gives a
/// handler with [handle] or [handleBatch], required, then any setting,
/// each at most once. A setting given twice, or once
/// `QueueCapability.open` has read the queue, is refused.
///
/// ```dart
/// @queue
/// QueueClient<WelcomeEmail> welcomeEmails(
///   QueueClientBuilder<WelcomeEmail> q,
/// ) => q
///   ..handle((message) => sendWelcome(message.data))
///   ..retries(3)
///   ..timeout(const Duration(minutes: 2));
/// ```
final class QueueClientBuilder<T extends JsonModel> extends QueueClient<T> {
  /// The settings of the queue named [name], which the generated code
  /// passes.
  ///
  /// Throws an [ArgumentError] for a name that is not 3 to 58 lowercase
  /// letters, digits or dashes starting with a letter, or that ends with
  /// `-dead` ([QueueName.new]).
  QueueClientBuilder(super.name) : super._();

  /// Runs the jobs of this queue one by one with [handle].
  ///
  /// ```dart
  /// q..handle((message) => sendWelcome(message.data));
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] when this queue has a handler
  /// already, and a [StateError] once it is open or after [batchSize],
  /// which only a batched handler reads.
  void handle(Future<void> Function(QueueMessage<T> message) handle) {
    _seal.check('handler', _handler);
    if (_batchSize != null) {
      throw StateError('The queue $name has a batch size: use handleBatch.');
    }
    _handler = EachHandler(handle);
  }

  /// Runs the jobs of this queue up to ten at a time with [handleBatch],
  /// acknowledged or retried together.
  ///
  /// Batches serve the jobs that are cheaper together: one insert for ten
  /// rows, one call for ten recipients. A failure tries every job of the
  /// batch again.
  ///
  /// ```dart
  /// q
  ///   ..handleBatch((messages) => Database.auditRows.insertAll([
  ///         for (final m in messages) m.data,
  ///       ]))
  ///   ..batchSize(5);
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] when this queue has a handler
  /// already, and a [StateError] once it is open.
  void handleBatch(
    Future<void> Function(List<QueueMessage<T>> messages) handleBatch,
  ) {
    _seal.check('handler', _handler);
    _handler = BatchHandler(handleBatch);
  }

  /// Tries a failed job again up to [times] times, 5 without this call,
  /// before it goes to the dead-letter queue: [times] plus one tries in
  /// all.
  ///
  /// Throws an [ArgumentError] for a negative [times].
  void retries(int times) {
    _seal.check('retries', _retries);
    if (times < 0) throw ArgumentError.value(times, 'times', 'is negative');
    _retries = times;
  }

  /// Runs at most [handlers] handlers at once on each instance: 10 without
  /// this call, 1 for a batched queue.
  ///
  /// Throws an [ArgumentError] for fewer than one.
  void concurrency(int handlers) {
    _seal.check('concurrency', _concurrency);
    if (handlers < 1) {
      throw ArgumentError.value(handlers, 'handlers', 'must be 1 or more');
    }
    _concurrency = handlers;
  }

  /// Hands a batched handler at most [size] jobs at a time, 10 without this
  /// call.
  ///
  /// Throws an [ArgumentError] for a size outside 1 to 10, and a
  /// [StateError] for a queue whose handler, given by [handle], runs its
  /// jobs one by one.
  void batchSize(int size) {
    _seal.check('batch size', _batchSize);
    if (_handler != null && _handler!.resized(size) == null) {
      throw StateError('The queue $name runs its jobs one by one.');
    }
    if (size < 1 || size > BatchHandler.maxSize) {
      throw ArgumentError.value(
        size,
        'size',
        'must be from 1 to ${BatchHandler.maxSize}',
      );
    }
    _batchSize = size;
  }

  /// Waits at most [limit] for a handler before its attempt counts as
  /// failed, 5 minutes without this call.
  ///
  /// The handler is not stopped, only no longer waited for: it is one more
  /// reason for a handler to be safe to run twice. Throws an
  /// [ArgumentError] for a limit that is not positive or longer than
  /// [QueueClient.maxProcessingTimeout].
  void timeout(Duration limit) {
    _seal.check('timeout', _timeout);
    if (limit <= Duration.zero || limit > QueueClient.maxProcessingTimeout) {
      throw ArgumentError.value(
        limit,
        'limit',
        'must be positive and at most ${QueueClient.maxProcessingTimeout}',
      );
    }
    _timeout = limit;
  }

  /// Waits [first] before the first retry, doubled at each following one up
  /// to [max]: 1 second and 5 minutes without this call.
  ///
  /// Throws an [ArgumentError] for a wait that is not positive, or a [max]
  /// shorter than [first].
  void backoff(Duration first, {required Duration max}) {
    _seal.check('backoff', _backoff);
    if (first <= Duration.zero || max < first) {
      throw ArgumentError(
        'first must be positive, and max at least first',
      );
    }
    _backoff = (first, max);
  }

  /// Chooses the wait before a retry from the error that failed the job.
  ///
  /// [wait] is called with the error and the attempt that just failed, and
  /// returns the wait, or `null` for the doubling wait of [backoff]. It lets
  /// a timeout come back sooner than a refusal, or a provider's own
  /// `Retry-After` be followed. A job that must not come back at all throws
  /// a `JobDiscarded` instead.
  ///
  /// ```dart
  /// q
  ///   ..retryWhen((error, attempt) => switch (error) {
  ///         TimeoutException() => const Duration(seconds: 30),
  ///         _ => null,
  ///       });
  /// ```
  void retryWhen(RetryWait wait) {
    _seal.check('retry wait', _retryWait);
    _retryWait = wait;
  }

  /// Lets one job per key through within [within], and drops the others.
  ///
  /// [key] names the work a job does, such as the account it reminds: a
  /// second job with the same key, pushed while the first one's [within]
  /// runs, is dropped with a log line. The key is taken when the job
  /// leaves, at push outside a transaction and once it commits inside one,
  /// and expires on its own: a job that fails does not open the gate early.
  ///
  /// ```dart
  /// q
  ///   ..unique((job) => job.accountId, within: const Duration(hours: 1));
  /// ```
  ///
  /// Throws an [ArgumentError] for a [within] that is not positive.
  void unique(String Function(T job) key, {required Duration within}) {
    _seal.check('gate', _gate);
    if (within <= Duration.zero) {
      throw ArgumentError.value(within, 'within', 'must be positive');
    }
    _gate = UniqueSetting(key, within: within);
  }

  /// Runs a job [quiet] after the last push of its key, with the data of
  /// that last push.
  ///
  /// Each push of a key waits [quiet] and replaces the job of the same key
  /// still waiting: a burst of pushes, like an index to rebuild after each
  /// edit, runs once when the edits stop. A push of a debounced queue takes
  /// no delay of its own.
  ///
  /// ```dart
  /// q
  ///   ..debounce((job) => job.documentId, quiet: const Duration(seconds: 5));
  /// ```
  ///
  /// Throws an [ArgumentError] for a [quiet] that is not positive.
  void debounce(String Function(T job) key, {required Duration quiet}) {
    _seal.check('gate', _gate);
    if (quiet <= Duration.zero) {
      throw ArgumentError.value(quiet, 'quiet', 'must be positive');
    }
    _gate = DebounceSetting(key, quiet: quiet);
  }

  /// Runs at most [jobs] jobs per [per] across every instance, or per
  /// bucket when [by] names one for each job.
  ///
  /// It protects what the handler calls, a provider that allows a hundred
  /// calls a minute for instance. A job over the limit is not failed: it
  /// waits for the limit to come back, at the same attempt. The count lives
  /// in Valkey, through the rate limiter of `RateLimiter.open`, so it holds
  /// for the whole fleet, not per instance. A count that cannot be read
  /// does not fail the job either: it waits `JobJudge.limitUnreadable` and
  /// asks again, at the same attempt.
  ///
  /// ```dart
  /// q
  ///   ..rateLimit(100, per: const Duration(minutes: 1));
  /// ```
  ///
  /// Throws an [ArgumentError] for fewer than one job or a [per] that is
  /// not positive.
  void rateLimit(
    int jobs, {
    required Duration per,
    String Function(T job)? by,
  }) {
    _seal.check('rate limit', _rateLimit);
    if (jobs < 1 || per <= Duration.zero) {
      throw ArgumentError('jobs must be 1 or more, and per positive');
    }
    _rateLimit = JobRateLimit(
      RateLimit(
        key: 'queue:$name',
        limit: jobs,
        window: per,
        penalty: per,
        maxPenalty: per,
        strikeMemory: per,
      ),
      by,
    );
  }
}
