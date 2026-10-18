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

import 'package:scribe/src/capabilities/storage/cache/cache_store.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// A lock shared by every instance of the server, on the cache store.
///
/// It is held under a random token for a lease, and released only by its
/// holder, so a holder whose lease ran out cannot free a lock someone else
/// took since. A cron claims one per occurrence and one while a try runs,
/// and a cache one per key it computes.
///
/// ```dart
/// final lock = DistributedLock('cron:cleanup:2026-10-01T03:00Z',
///     hold: const Duration(minutes: 10));
/// if (await lock.claim()) {
///   try { ... } finally { await lock.release(); }
/// }
/// ```
final class DistributedLock {
  /// A lock under [key], held for [hold] once claimed.
  DistributedLock(this.key, {required this.hold}) : _token = Identifier.next();

  /// The key the lock lives under.
  final String key;

  /// How long a claim holds the lock if it is not released.
  final Duration hold;

  /// The random token this holder writes under [key], which [release] and
  /// [extend] compare.
  final String _token;

  /// Takes the lock, and answers whether it was free.
  Future<bool> claim() => CacheStore.current.claim(key, _token, hold);

  /// Gives the lock back, and answers whether this holder still had it.
  Future<bool> release() => CacheStore.current.release(key, _token);

  /// Writes [write] to the cache store and gives the lock back, in one
  /// atomic step, only if this holder still has the lock, and answers
  /// whether it did.
  ///
  /// A holder that computed a value under the lock publishes it this way.
  /// A lock lost since, expired, or removed by someone who changed the
  /// source, means the value may be stale, so nothing is written
  /// ([CacheStore.releaseAfter]).
  ///
  /// ```dart
  /// if (await lock.claim()) {
  ///   final text = await compute();
  ///   await lock.releaseAfter(('report/2026-10', text, const Duration(hours: 1)));
  /// }
  /// ```
  Future<bool> releaseAfter(CacheWrite write) =>
      CacheStore.current.releaseAfter(write, key, _token);

  /// Holds the lock for [hold] from now, and answers whether this holder
  /// still had it.
  ///
  /// A holder whose work outlives [hold] extends it while it works, so a
  /// short [hold] frees the lock soon after a holder dies without freeing
  /// it under one that is still working.
  Future<bool> extend() => CacheStore.current.extend(key, _token, hold);
}
