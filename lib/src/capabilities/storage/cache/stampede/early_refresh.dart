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

/// The source of the draws of [refreshesEarly], which needs no security.
final Random _random = Random();

/// Whether a reader at [now] recomputes an entry expiring at [expiresAt],
/// whose computation took [cost], before it expires, with the eagerness
/// [beta].
///
/// Without it, every reader of a popular key misses at the same instant
/// when the entry expires, and all of them compute it at once. It is the
/// rule of *Optimal Probabilistic Cache Stampede Prevention* (Vattani,
/// Chierichetti and Lowenstein, 2015): a reader draws
/// `cost × beta × -ln(random)` and refreshes when that much time from now
/// reaches the expiry. Readers of one key volunteer at random, earlier as
/// the expiry nears, and the window grows with the cost of the computation:
/// a cheap value is never refreshed early, an expensive one well before
/// anyone would wait for it.
///
/// A [beta] of zero, or a [cost] of zero, never refreshes early. [draw], a
/// number in (0, 1], replaces the random draw, for a test. The cache asks
/// it on every hit.
///
/// ```dart
/// refreshesEarly(
///   now: Clock.now(),
///   expiresAt: entry.expiresAt,
///   cost: const Duration(milliseconds: 200),
///   beta: 1,
/// ); // true now and then as the expiry nears, more often the nearer it is
/// ```
bool refreshesEarly({
  required DateTime now,
  required DateTime expiresAt,
  required Duration cost,
  required double beta,
  double? draw,
}) {
  if (beta <= 0 || cost == Duration.zero) return false;
  final roll = draw ?? (1 - _random.nextDouble());
  final head = cost.inMicroseconds * beta * -log(roll);
  return now.add(Duration(microseconds: head.round())).isAfter(expiresAt);
}
