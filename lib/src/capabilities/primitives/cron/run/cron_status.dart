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

/// How the last try of a cron ended, or that it is still running.
///
/// The state of a cron (`CronState.lastStatus`) and its callbacks
/// (`CronEvent.status`) say how a try went in one word, which a route of
/// supervision can turn into an answer: a cron whose last try [failed] or
/// [timedOut] needs a look.
///
/// A supervision route reads it from the states of every cron.
///
/// ```dart
/// final unhealthy = (await CronCapability.states())
///     .where((s) => s.lastStatus == CronStatus.failed || s.lastStatus == CronStatus.timedOut);
/// ```
enum CronStatus {
  /// The try started and has not ended.
  running,

  /// The work returned without throwing.
  succeeded,

  /// The work threw; the type of what it threw is recorded, not its message.
  failed,

  /// The work outlived the timeout of its cron and was asked to stop.
  timedOut,
}
