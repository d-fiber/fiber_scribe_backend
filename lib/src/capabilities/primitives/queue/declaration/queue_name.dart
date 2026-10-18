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

import 'package:scribe/src/capabilities/shared/name_rule.dart';

/// The name of a queue at its broker, and of the dead-letter queue that
/// goes with it.
///
/// A queue lives under its name at three brokers, as a Valkey stream, an
/// SQS queue and a Pub/Sub topic, each with its own limits, and every queue
/// has a dead-letter queue whose name adds [deadSuffix]. Written as plain
/// strings, the rule and the suffix would be rebuilt at each place that
/// declares, buries or caps a queue; here they are written once, and a
/// name that went through [QueueName.new] is known to be valid.
///
/// [QueueName.new] checks a declared name; [QueueName.trusted] takes the
/// name a broker is handed as it is, a dead-letter one included; [dead]
/// and [isDead] go from a queue to its dead-letter queue and tell them
/// apart. It is a `String`, so it goes wherever a name is expected.
///
/// ```dart
/// final name = QueueName('emails');
/// name.dead; // 'emails-dead'
/// name.dead.isDead; // true
/// ```
extension type const QueueName._(String value) implements String {
  /// The name [value] a queue is declared with.
  ///
  /// Throws an [ArgumentError] for a name that is not 3 to 58 lowercase
  /// letters, digits or dashes starting with a letter, the names the three
  /// brokers all accept, or that ends with [deadSuffix], which only a
  /// dead-letter queue does.
  factory QueueName(String value) {
    if (!_rule.accepts(value) || value.endsWith(deadSuffix)) {
      throw ArgumentError.value(
        value,
        'name',
        'must be ${_rule.description}, and not end with "$deadSuffix"',
      );
    }
    return QueueName._(value);
  }

  /// The name [value] a broker is handed, taken without a check: the
  /// broker serves the queues and the dead-letter queues alike, whose names
  /// were checked when the queue was declared.
  const QueueName.trusted(this.value);

  /// What the name of a dead-letter queue adds to the name of its queue.
  static const String deadSuffix = '-dead';

  /// The rule of a declared name, 3 to 58 characters, 63 once [deadSuffix]
  /// is added.
  static const NameRule _rule = NameRule(min: 3, max: 58);

  /// The name of the dead-letter queue of this queue.
  QueueName get dead => QueueName._('$value$deadSuffix');

  /// Whether this is the name of a dead-letter queue.
  bool get isDead => value.endsWith(deadSuffix);
}
