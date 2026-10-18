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
import 'package:scribe/src/types/scope/system.dart';

/// A job as its handler sees it: its identifier, its data, and the attempt
/// this run is.
///
/// A handler needs more than the job. Its identifier lets it do the work once
/// even when the message comes twice; its attempt lets it act differently on
/// the last try; and the proof that it serves no account lets it write where
/// a request could not.
///
/// It holds three values the consumer reads from the envelope and the broker,
/// and [system], the proof for the owner filter of the database.
///
/// A handler takes it as its argument.
///
/// ```dart
/// @queue
/// QueueClient<Invoice> invoices(QueueClientBuilder<Invoice> q) => q
///   ..handle((message) async {
///     final sent = await Database.sentInvoices
///         .unscoped(message.system)
///         .where((s) => s.jobId.eq(message.id.value))
///         .exists();
///     if (sent) return;
///     await sendInvoice(message.data);
///   });
/// ```
@immutable
final class QueueMessage<T> {
  /// A message [id] carrying [data], at its [attempt].
  const QueueMessage({
    required this.id,
    required this.data,
    required this.attempt,
  });

  /// The identifier given when the job was pushed, kept across retries.
  ///
  /// A handler that must not do its work twice keys on it, by its
  /// `JobId.value`.
  final JobId<T> id;

  /// The job, read back as its model from the JSON its `toJson` wrote.
  final T data;

  /// Which attempt this delivery is, starting at one.
  ///
  /// It counts the retries this package scheduled and the deliveries the
  /// broker made again after an instance died, so it cannot fall behind
  /// what happened.
  final int attempt;

  /// The proof that the handler serves no account, which lets it read and
  /// write an owned table past its owner filter,
  /// `Database.orders.unscoped(message.system)`.
  System get system => System.trusted('job:${id.value}');
}
