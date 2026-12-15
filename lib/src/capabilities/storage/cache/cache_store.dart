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

import '../../../types/errors/programming_error.dart';

/// One entry [CacheStore.setMany] writes: its key, its text and how long
/// it lives.
///
/// The fields are positional, so that a store written against the bare
/// record `(String, String, Duration)` still implements the port.
///
/// ```dart
/// const CacheWrite write = ('sessions/42', '{"v":1}', Duration(minutes: 5));
/// ```
typedef CacheWrite = (String key, String value, Duration ttl);

/// Where cache entries and locks live: the port the cache is written
/// against.
///
/// Valkey fills it in production; a test fills it with the in-memory store
/// of `package:fiber_scribe_backend/testing.dart`. Both pass the same conformity suite,
/// which is what makes them interchangeable.
abstract interface class CacheStore {
  /// The store of every cache, null until [use] gives one.
  static CacheStore? _current;

  /// The store the cache uses, the one given to [use]: Valkey once
  /// `CacheCapability.open` ran, or a test's in-memory store.
  ///
  /// Throws a [BindingError] before either, which says that the server
  /// opens Valkey and that a test gives its own store.
  static CacheStore get current =>
      _current ??
      (throw BindingError.byServer(
        'the cache',
        testing: 'call CacheStore.use with a MemoryCacheStore',
      ));

  /// Makes [store] the store of every cache, and answers the previous one.
  ///
  /// Answering the previous store lets a test put it back when it ends.
  ///
  /// ```dart
  /// final previous = CacheStore.use(MemoryCacheStore());
  /// addTearDown(() => CacheStore.use(previous));
  /// ```
  static CacheStore? use(CacheStore? store) {
    final previous = _current;
    _current = store;
    return previous;
  }

  /// The value under [key], or `null` when there is none or it expired.
  Future<String?> get(String key);

  /// The values under [keys], in the same order, in one round trip.
  Future<List<String?>> getMany(List<String> keys);

  /// Writes [value] under [key], to expire after [ttl].
  Future<void> set(String key, String value, Duration ttl);

  /// Writes every entry of [entries], each with its own lifetime, in one
  /// round trip.
  Future<void> setMany(List<CacheWrite> entries);

  /// Removes [keys]; a key that does not exist is not an error.
  Future<void> delete(List<String> keys);

  /// Writes [token] under [key] only if nothing is there, for [hold], and
  /// answers whether it did.
  Future<bool> claim(String key, String token, Duration hold);

  /// Removes [key] only if it still holds [token], and answers whether it
  /// did.
  Future<bool> release(String key, String token);

  /// Holds [key] for [hold] from now, only if it still holds [token], and
  /// answers whether it did.
  Future<bool> extend(String key, String token, Duration hold);

  /// Writes [write] and removes the lock [key], in one atomic step, only
  /// if [key] still holds [token], and answers whether it did.
  ///
  /// A holder that computed a value under its lock publishes it this way. A
  /// lock that someone removed or took since means the value may be stale,
  /// computed from a source that changed while it ran: the cache removes
  /// the lock of a key together with its entry, so a holder whose lock is
  /// gone writes nothing, and the removal wins. Checked apart from the
  /// write, the lock could be removed between the check and the write,
  /// which is why both are one step.
  ///
  /// ```dart
  /// final kept = await store.releaseAfter(
  ///   ('sessions/42', text, const Duration(minutes: 5)),
  ///   'lock:sessions/42',
  ///   token,
  /// );
  /// ```
  Future<bool> releaseAfter(CacheWrite write, String key, String token);
}
