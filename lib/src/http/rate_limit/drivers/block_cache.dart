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

import 'dart:collection';

/// The buckets this instance knows to be blocked, and until when.
///
/// A call made while its bucket is blocked is refused without being
/// counted, so the answer of Valkey is known in advance: the instance gives
/// it without a round trip, and a caller hammering a blocked bucket costs
/// Valkey nothing. The deadline is read on a monotonic clock started when
/// Valkey answered, so it ends a few milliseconds after the block in Valkey,
/// never before.
///
/// The cache holds at most [capacity] buckets and forgets the oldest first,
/// so a flood of distinct callers cannot grow it.
final class BlockCache {
  /// The most buckets remembered at once.
  static const int capacity = 10000;

  /// The monotonic clock the deadlines are read on, started with this cache.
  final Stopwatch _clock = Stopwatch()..start();

  /// The end of the block of each bucket, in microseconds on [_clock], the
  /// oldest entry first.
  final LinkedHashMap<String, int> _ends = LinkedHashMap();

  /// How long [key] stays blocked, or `null` when it is not known blocked.
  Duration? remaining(String key) {
    final end = _ends[key];
    if (end == null) return null;
    final left = end - _clock.elapsedMicroseconds;
    if (left > 0) return Duration(microseconds: left);
    _ends.remove(key);
    return null;
  }

  /// Remembers that [key] is blocked for [duration].
  void block(String key, Duration duration) {
    _ends.remove(key);
    if (_ends.length >= capacity) _ends.remove(_ends.keys.first);
    _ends[key] = _clock.elapsedMicroseconds + duration.inMicroseconds;
  }
}
