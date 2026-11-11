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
import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/consumer/message_actions.dart';

/// What becomes of a message the consumer holds.
///
/// A message ends in one of three ways, whatever made it end: done,
/// waiting for another try, or dead. A success, a retry, a snooze, a rate
/// limit, a discard and an unreadable body all come down to those three,
/// and the consumer applies them the same way for a job alone or for a
/// batch.
///
/// A settlement is [Acknowledged], [Parked] or [Buried], each applying
/// itself to a message through the [MessageActions] of its queue. The
/// class is sealed: a fourth end is a decision, and the compiler lists
/// every place it touches.
///
/// The consumer decides the settlement of each message, then applies
/// it.
///
/// ```dart
/// await const Buried('unreadable').apply(message, actions);
/// ```
@immutable
sealed class Settlement {
  /// A settlement, built by a subclass.
  const Settlement();

  /// Ends [message] this way, through [actions].
  Future<void> apply(ReceivedMessage message, MessageActions actions);
}

/// A message whose job is done: removed for good.
final class Acknowledged extends Settlement {
  /// The settlement of a job done.
  const Acknowledged();

  @override
  Future<void> apply(ReceivedMessage message, MessageActions actions) =>
      actions.acknowledge(message);
}

/// A message whose job runs again at [attempt] after [delay]: a retry, a
/// snooze, or a job over its rate limit.
final class Parked extends Settlement {
  /// The settlement of a job run again at [attempt] after [delay].
  const Parked(this.attempt, this.delay);

  /// The attempt the job runs at next: the following one for a retry, the
  /// same for a snooze or a rate limit.
  final int attempt;

  /// How long the job waits before it runs again.
  final Duration delay;

  @override
  Future<void> apply(ReceivedMessage message, MessageActions actions) =>
      actions.park(message, attempt, delay);
}

/// A message moved to the dead-letter queue, for [reason].
final class Buried extends Settlement {
  /// The settlement of a job given up on for [reason].
  const Buried(this.reason);

  /// Why the job died, written to the log: out of attempts, discarded, or
  /// unreadable.
  final String reason;

  @override
  Future<void> apply(ReceivedMessage message, MessageActions actions) =>
      actions.bury(message, reason);
}
