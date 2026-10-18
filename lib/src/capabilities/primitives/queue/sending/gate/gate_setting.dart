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

import 'package:scribe/src/capabilities/primitives/queue/sending/gate/job_gate.dart';

/// The gate a queue declared with `unique` or `debounce`, which each job
/// pushed to it passes through.
///
/// The two settings differ in more than their gate: a debounce owns the
/// delay of a push, its quiet, so a push that names its own delay is
/// refused, while a unique gate lets the push choose. Each setting says so
/// itself, so the queue never asks which one it holds.
///
/// ```dart
/// final setting = DebounceSetting<Email>((email) => email.to, quiet: minute);
/// setting.gateOf(email); // a DebounceGate keyed on the recipient
/// setting.acceptsDelay; // false
/// ```
sealed class GateSetting<T> {
  /// A setting keyed by [key].
  const GateSetting(this.key);

  /// The key of a job: two jobs with the same key share the gate.
  final String Function(T job) key;

  /// The gate [job] passes through.
  ///
  /// Throws an [ArgumentError] when the key of [job] is not a usable key.
  JobGate gateOf(T job);

  /// Whether a push to the queue may name its own delay.
  bool get acceptsDelay;
}

/// The setting of `QueueClient.unique`: a second job with the same key, pushed
/// within [within] of the first, is dropped.
final class UniqueSetting<T> extends GateSetting<T> {
  /// The setting that keeps one job per key for [within].
  const UniqueSetting(super.key, {required this.within});

  /// How long a key stays taken after its job is pushed.
  final Duration within;

  @override
  JobGate gateOf(T job) => UniqueGate(JobGate.checked(key(job)), within);

  @override
  bool get acceptsDelay => true;
}

/// The setting of `QueueClient.debounce`: jobs with the same key wait [quiet]
/// after the last one, and only that last one runs.
final class DebounceSetting<T> extends GateSetting<T> {
  /// The setting that runs the last job of a key once [quiet] passed.
  const DebounceSetting(super.key, {required this.quiet});

  /// How long a key must stay quiet before its last job runs.
  final Duration quiet;

  @override
  JobGate gateOf(T job) => DebounceGate(JobGate.checked(key(job)), quiet);

  @override
  bool get acceptsDelay => false;
}
