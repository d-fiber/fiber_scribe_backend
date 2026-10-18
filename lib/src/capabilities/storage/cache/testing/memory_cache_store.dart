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
import 'package:scribe/src/types/values/clock.dart';

/// A [CacheStore] in memory, whose lifetimes follow [Clock], for tests.
///
/// A test of the cache or of a lock needs neither Valkey nor real waiting:
/// with a `FixedClock`, an entry expires the moment the clock is advanced
/// past its lifetime.
///
/// ```dart
/// setUp(() => CacheStore.use(MemoryCacheStore()));
/// ```
final class MemoryCacheStore implements CacheStore {
  /// The value and the expiration of each key, expired entries included
  /// until they are read.
  final Map<String, (String, DateTime)> _entries = {};

  /// How many keys hold a live value.
  int get length => _entries.keys.where((key) => _live(key) != null).length;

  @override
  Future<String?> get(String key) async => _live(key);

  @override
  Future<List<String?>> getMany(List<String> keys) async => [
    for (final key in keys) _live(key),
  ];

  @override
  Future<void> set(String key, String value, Duration ttl) async =>
      _entries[key] = (value, Clock.now().add(ttl));

  @override
  Future<void> setMany(List<CacheWrite> entries) async {
    for (final (key, value, ttl) in entries) {
      await set(key, value, ttl);
    }
  }

  @override
  Future<void> delete(List<String> keys) async => keys.forEach(_entries.remove);

  @override
  Future<bool> claim(String key, String token, Duration hold) async {
    if (_live(key) != null) return false;
    await set(key, token, hold);
    return true;
  }

  @override
  Future<bool> release(String key, String token) async {
    if (_live(key) != token) return false;
    _entries.remove(key);
    return true;
  }

  @override
  Future<bool> extend(String key, String token, Duration hold) async {
    if (_live(key) != token) return false;
    await set(key, token, hold);
    return true;
  }

  @override
  Future<bool> releaseAfter(CacheWrite write, String key, String token) async {
    if (_live(key) != token) return false;
    final (entryKey, value, ttl) = write;
    _entries[entryKey] = (value, Clock.now().add(ttl));
    _entries.remove(key);
    return true;
  }

  /// The value of [key] while it lives, or null once [Clock.now] reaches its
  /// expiration, which removes it.
  String? _live(String key) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (!entry.$2.isAfter(Clock.now())) {
      _entries.remove(key);
      return null;
    }
    return entry.$1;
  }
}
