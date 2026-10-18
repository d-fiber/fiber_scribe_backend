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

/// The keys a cron writes in the cache store, all named from the name of the
/// cron.
///
/// A project that moves to another target takes its Valkey with it or
/// starts it empty, and has to know what lives there: these five keys are
/// everything a cron writes, the two locks that keep the fleet in step and
/// the three of its state. Written in one place, a new key cannot slip in
/// unseen, and a rename of the scheme touches one file.
///
/// | Key | Holds |
/// | --- | --- |
/// | `cron:lock:<name>:<instant>` | the lock of one occurrence, [occurrence] |
/// | `cron:running:<name>` | the lease of the try that runs, [running] |
/// | `cron:state:<name>` | the last try, as JSON, [lastTry] |
/// | `cron:success:<name>` | the instant of the last success, [lastSuccess] |
/// | `cron:paused:<name>` | the pause, [paused] |
///
/// The locks of the scheduler and the state store build their keys here.
///
/// ```dart
/// const keys = CronKeys('daily-digest');
/// keys.paused; // 'cron:paused:daily-digest'
/// ```
extension type const CronKeys(String cron) {
  /// The key of the lock of the occurrence at [at], counted in
  /// milliseconds since the epoch so that each occurrence has its own.
  String occurrence(DateTime at) =>
      'cron:lock:$cron:${at.millisecondsSinceEpoch}';

  /// The key of the lease held while a try of this cron runs.
  String get running => 'cron:running:$cron';

  /// The key of the last try of this cron.
  String get lastTry => 'cron:state:$cron';

  /// The key of the last success of this cron.
  String get lastSuccess => 'cron:success:$cron';

  /// The key of the pause of this cron.
  String get paused => 'cron:paused:$cron';
}
