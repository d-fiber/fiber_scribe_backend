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

import 'package:scribe/src/capabilities/primitives/queue/job/queue_message.dart';

/// The code that runs the jobs of a queue, one by one or in batches.
///
/// A queue runs its jobs one at a time, or ten at a time when they are
/// cheaper together. If the consumer asked which kind it reads, every place
/// that hands out messages would branch on it, and a third kind would have
/// to find them all.
///
/// [size] says how many messages one call takes, [defaultConcurrency]
/// how many calls go at once when the queue does not say, and [run] calls
/// the code of the project on a group. The consumer hands out groups of
/// [size] and never asks the kind; the class is sealed, so a third kind is
/// a decision the compiler follows.
///
/// `QueueClient.new` and `QueueClient.batched` build it, and the consumer calls it on
/// each group it hands out.
///
/// ```dart
/// await queue.handler.run(messages.take(queue.handler.size).toList());
/// ```
sealed class QueueHandler<T> {
  /// A handler, built by a subclass.
  const QueueHandler();

  /// The most messages one call of [run] takes.
  int get size;

  /// How many calls of [run] go at once on each instance when the queue
  /// does not say: ten jobs one by one, or one batch, since a batch is
  /// already ten jobs.
  int get defaultConcurrency;

  /// Runs [messages], at most [size] of them, and completes when the code
  /// of the project is done with them.
  Future<void> run(List<QueueMessage<T>> messages);

  /// This handler taking at most [size] messages per call, or `null` for a
  /// handler that runs its jobs one by one, whose size cannot change.
  ///
  /// `QueueClient.batchSize` calls it before the queue is open, and refuses the
  /// setting on a `null`.
  QueueHandler<T>? resized(int size);
}

/// A handler that runs one job at a time.
final class EachHandler<T> extends QueueHandler<T> {
  /// A handler running [handle] on each message.
  const EachHandler(this.handle);

  /// The code of the project, run on one message.
  final Future<void> Function(QueueMessage<T> message) handle;

  @override
  int get size => 1;

  @override
  int get defaultConcurrency => 10;

  @override
  Future<void> run(List<QueueMessage<T>> messages) => handle(messages.single);

  @override
  QueueHandler<T>? resized(int size) => null;
}

/// A handler that runs several jobs together, acknowledged or retried
/// together.
final class BatchHandler<T> extends QueueHandler<T> {
  /// A handler running [handle] on batches of up to [size] messages.
  const BatchHandler(this.handle, {this.size = maxSize});

  /// The largest batch SQS hands out at once, and the default [size].
  static const int maxSize = 10;

  /// The code of the project, run on a batch of messages.
  final Future<void> Function(List<QueueMessage<T>> messages) handle;

  /// The most messages one batch takes, 1 to [maxSize], which
  /// `QueueClient.batchSize` chooses before the queue is open.
  @override
  final int size;

  @override
  int get defaultConcurrency => 1;

  @override
  Future<void> run(List<QueueMessage<T>> messages) => handle(messages);

  @override
  QueueHandler<T> resized(int size) => BatchHandler(handle, size: size);
}
