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

import 'package:scribe/src/capabilities/primitives/queue/addressing/queue_keys.dart';
import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/delayed/delayed_jobs.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/outgoing_job.dart';

/// The way out of a job: through its gate, then to the broker, or to the
/// delayed jobs for its delay.
///
/// A job leaves from three places, a push outside a transaction, the relay
/// of the outbox once a transaction commits, and a gate that let it
/// through. All three must apply the same rule, a delay waits in [delayed]
/// and the rest goes to the broker, or a job would behave differently by
/// where it was pushed from.
///
/// [send] hands the job to its gate when it has one, and [leave] sends it
/// on without a gate; a gate calls [leave] once it lets the job through,
/// and names its own Valkey keys by [keys].
///
/// `QueueRuntime.open` builds one, and the outbox and the gates share it.
///
/// ```dart
/// await departure.send('receipts', OutgoingJob(id, body, gate), Duration.zero);
/// ```
final class Departure {
  /// The way out to [broker], parking delayed jobs in [delayed], with the
  /// keys of the gates named by [keys].
  const Departure(this.broker, this.delayed, this.keys);

  /// The broker a job is published to.
  final Broker broker;

  /// Where a job waits for its delay.
  final DelayedJobs delayed;

  /// The names of the queue keys in Valkey, with the prefix of `QUEUE_URL`,
  /// under which a unique gate takes its key.
  final QueueKeys keys;

  /// Sends [job] to [queue] after [delay], through the gate of [job], or
  /// straight on when it has none.
  Future<void> send(String queue, OutgoingJob job, Duration delay) =>
      switch (job.gate) {
        final gate? => gate.pass(queue, job, delay, this),
        null => leave(queue, job.body, delay),
      };

  /// Parks [body] for [queue] for [delay] when there is one, and publishes
  /// it otherwise.
  Future<void> leave(String queue, String body, Duration delay) =>
      delay > Duration.zero
      ? delayed.park(queue, body, delay)
      : broker.publish(queue, body);
}
