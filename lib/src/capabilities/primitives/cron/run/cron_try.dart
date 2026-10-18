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
import 'package:scribe/src/capabilities/primitives/cron/cron_client.dart';

/// One try of an occurrence of a cron, as the loop and its observers name it.
///
/// The lock, the runner, the state and the callbacks all need to say "the second
/// try of the occurrence of 03:00 of the sweep", and a single value keeps the
/// three parts together, where three parameters would travel apart.
///
/// It holds the cron, the scheduled instant of the occurrence, and the number
/// of the try. It differs from `CronRun`, which is what the work sees: a
/// `CronTry` stays inside the crons of scribe.
///
/// The loop builds the first try of an occurrence, and [next] the ones after.
///
/// ```dart
/// final first = CronTry(sweep, DateTime.utc(2026, 10, 1, 3));
/// final second = first.next;  // the same occurrence, number 2
/// log.warning('attempt failed', fields: second.fields);
/// ```
@immutable
final class CronTry {
  /// The try numbered [number] of [occurrence] of [cron].
  const CronTry(this.cron, this.occurrence, {this.number = 1});

  /// The cron tried.
  final CronClient cron;

  /// The occurrence, in UTC, as `CronRun.occurrence` names it.
  final DateTime occurrence;

  /// The number of this try within its occurrence, starting at one.
  final int number;

  /// The try after this one, of the same occurrence, which a retry runs.
  CronTry get next => CronTry(cron, occurrence, number: number + 1);

  /// The fields that name this try in a line of the log: the cron, the
  /// occurrence, and the number of the try from the second one on.
  ///
  /// ```dart
  /// {'cron': 'sweep', 'occurrence': '2026-10-01T03:00:00.000Z', 'attempt': 2}
  /// ```
  Map<String, Object?> get fields => {
    'cron': cron.name,
    'occurrence': occurrence.toIso8601String(),
    if (number > 1) 'attempt': number,
  };
}
