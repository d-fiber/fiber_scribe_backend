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

/// The changes waiting for their reaction, as `Postgres.changeBacklog`
/// reads them from the outbox.
///
/// A reaction runs shortly after its change commits; a backlog that grows,
/// or an oldest change that ages, says the reactions are slower than the
/// writes or keep failing, and failed changes wait for a fix and
/// `Postgres.retryFailedChanges`.
///
/// A health check or a dashboard reads it:
///
/// ```dart
/// final backlog = await Postgres.changeBacklog();
/// if (backlog.failed > 0) log.warning('reactions failed', fields: {'changes': backlog.failed});
/// ```
@immutable
final class ChangeBacklog {
  /// A backlog of [waiting] changes, the oldest made at [oldest], and
  /// [failed] changes whose reaction failed every attempt.
  const ChangeBacklog({
    required this.waiting,
    required this.oldest,
    required this.failed,
  });

  /// How many changes wait for their reaction or for their next attempt,
  /// counted up to 100,000.
  final int waiting;

  /// When the oldest waiting change was made, or null when none waits.
  final DateTime? oldest;

  /// How many changes failed every attempt and wait for
  /// `Postgres.retryFailedChanges`, counted up to 100,000.
  final int failed;
}
