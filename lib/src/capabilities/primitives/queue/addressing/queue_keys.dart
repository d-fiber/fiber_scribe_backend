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

import 'package:engine/services.dart' show ValkeyQueueKeys;

/// The names of the keys the queues keep in Valkey, each starting with the
/// prefix of `QUEUE_URL`.
///
/// Two environments, a staging and a production, may share one Valkey.
/// Without a prefix of their own they would share the parked jobs, and the
/// publishing loop of either would hand the due jobs of the other to its
/// own broker; they would share the unique keys too, and a job of one
/// would be dropped as a duplicate of a job of the other. The prefix that
/// sets the queue names apart at Pub/Sub or SQS sets the Valkey keys apart
/// as well, so one setting separates an environment everywhere.
///
/// Every key starts with [prefix]. The keys one Lua script touches
/// together share one hash tag, the name of [delayed] between braces, so
/// that Valkey Cluster puts them in one slot: [delayed] itself carries no
/// braces and hashes whole, which gives the slot of that tag. An empty
/// prefix gives `q:delayed`, `{q:delayed}:ids` and so on.
///
/// `QueueCapability.open` builds one from the address of the broker, and the
/// delayed jobs, the unique gate and the Valkey broker name their keys
/// through it.
///
/// ```dart
/// const keys = QueueKeys('staging-');
/// keys.delayed; // staging-q:delayed
/// keys.delayedIds; // {staging-q:delayed}:ids
/// keys.unique('reminders', 'account-1'); // staging-q:unique:reminders:account-1
/// ```
final class QueueKeys {
  /// The keys of the environment whose names start with [prefix].
  const QueueKeys(this.prefix);

  /// What every key starts with, the `prefix` of `QUEUE_URL`: at most 16
  /// lowercase letters, digits or dashes, empty when absent.
  final String prefix;

  /// The sorted set every parked job lives in, scored by its due time.
  String get delayed => _names.delayed;

  /// The hash from the identifier of a parked job to its member in
  /// [delayed], in the slot of [delayed].
  String get delayedIds => _names.delayedIds;

  /// The pointer to the job parked under [key] by the debounce of [queue],
  /// in the slot of [delayed].
  String debounce(String queue, String key) => _names.debounce(queue, key);

  /// The key a unique job of [queue] holds for [key] while its gate is
  /// shut.
  String unique(String queue, String key) => _names.unique(queue, key);

  /// The stream of [queue] on the Valkey broker.
  String stream(String queue) => _names.stream(queue);

  /// The names as the services of `scribe/core` write them, the same for
  /// every language, so that a TypeScript instance reaches the keys this
  /// one writes.
  ValkeyQueueKeys get _names => ValkeyQueueKeys(prefix);
}
