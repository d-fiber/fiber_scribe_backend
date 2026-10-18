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

import 'dart:math';

/// A duration as a service that counts in whole seconds takes it.
///
/// Valkey's `SET ... EX`, the visibility of an SQS message and the
/// acknowledgement deadline of Pub/Sub all count in whole seconds, and all
/// three read zero as something else than a short wait: a refusal, or a
/// message handed out again at once. Rounding down would turn half a second
/// into that zero, so a duration is rounded up, and never under one.
///
/// ```dart
/// const Duration(milliseconds: 400).wholeSeconds; // 1
/// const Duration(milliseconds: 1500).wholeSeconds; // 2
/// const Duration(minutes: 1).wholeSeconds; // 60
/// ```
extension WholeSeconds on Duration {
  /// This duration in whole seconds, rounded up, and one for a duration of
  /// zero or less.
  int get wholeSeconds =>
      max(1, (inMicroseconds / Duration.microsecondsPerSecond).ceil());
}
