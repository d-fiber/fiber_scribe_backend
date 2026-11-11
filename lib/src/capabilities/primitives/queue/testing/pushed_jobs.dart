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
import 'package:scribe/src/capabilities/primitives/queue/job/job_id.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/queue_message.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_client.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The jobs pushed while `QueueCapability.fake` is on, kept instead of sent.
///
/// A test of a route or a service checks that it pushed the right job,
/// with the right data, without a broker, a Valkey or a consumer loop, and
/// without waiting for a handler to run.
///
/// Every `push` and `pushAll` of every queue lands here, typed by the model
/// of its queue, with its identifier and its delay; [PushedJob.run] calls
/// the handler of its queue when the test wants to go one step further.
/// Gates, transactions and rate limits are not applied: the test sees what
/// the code asked for.
///
/// A test turns it on in `setUp`, and reads it by queue.
///
/// ```dart
/// final pushed = QueueCapability.fake();
/// await signUp(account);
/// expect(pushed.of(welcomeEmails).single.data.accountId, account.id);
/// ```
final class PushedJobs {
  /// The jobs kept, of every queue, in the order they were pushed.
  final List<PushedJob<JsonModel>> _jobs = [];

  /// The jobs pushed to [queue], in the order they were pushed.
  List<PushedJob<T>> of<T extends JsonModel>(QueueClient<T> queue) => [
    for (final job in _jobs)
      if (identical(job.queue, queue)) job as PushedJob<T>,
  ];

  /// Whether no job was pushed to any queue.
  bool get isEmpty => _jobs.isEmpty;

  /// Keeps [data], pushed to [queue] as the job [id] after [delay].
  @internal
  void record<T extends JsonModel>(
    QueueClient<T> queue,
    JobId<T> id,
    T data,
    Duration? delay,
  ) => _jobs.add(PushedJob<T>._(queue, id, data, delay));

  /// Removes the job [id], as `QueueClient.cancel` would, and answers whether it
  /// was there.
  @internal
  bool cancel(String id) {
    final before = _jobs.length;
    _jobs.removeWhere((job) => job.id.value == id);
    return _jobs.length < before;
  }
}

/// A job `QueueCapability.fake` kept, with what it was pushed with.
///
/// A test reads its [data] and [delay] to check what the code asked for,
/// and calls [run] to go on with the handler of its queue.
///
/// ```dart
/// final job = pushed.of(welcomeEmails).single;
/// expect(job.delay, isNull);
/// await job.run();
/// ```
@immutable
final class PushedJob<T extends JsonModel> {
  /// The job [id] holding [data], pushed to [queue] after [delay].
  const PushedJob._(this.queue, this.id, this.data, this.delay);

  /// The queue the job was pushed to.
  final QueueClient<T> queue;

  /// The identifier `push` answered.
  final JobId<T> id;

  /// The job, as the code pushed it.
  final T data;

  /// The delay the job was pushed with, or `null` for none.
  final Duration? delay;

  /// Runs the handler of [queue] on this job, at its first attempt, as the
  /// consumer would.
  ///
  /// It throws what the handler throws. A batched queue runs it as a batch
  /// of one.
  Future<void> run() {
    return queue.handler.run([
      QueueMessage<T>(id: id, data: data, attempt: 1),
    ]);
  }
}
