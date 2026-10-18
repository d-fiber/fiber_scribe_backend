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

import 'package:scribe/src/capabilities/shared/whole_seconds.dart';
import 'package:scribe/src/capabilities/storage/cache/cache_store.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_client.dart';

/// The Lua script that deletes the lock at `KEYS[1]` only while it still
/// holds the token `ARGV[1]`, and returns 1 when it did, 0 otherwise.
const String _release = '''
if redis.call("GET", KEYS[1]) == ARGV[1] then
  return redis.call("DEL", KEYS[1])
end
return 0''';

/// The Lua script that sets the lease of the lock at `KEYS[1]` to `ARGV[2]`
/// milliseconds only while it still holds the token `ARGV[1]`, and returns 1
/// when it did, 0 otherwise.
const String _extend = '''
if redis.call("GET", KEYS[1]) == ARGV[1] then
  return redis.call("PEXPIRE", KEYS[1], ARGV[2])
end
return 0''';

/// The Lua script that, only while the lock at `KEYS[2]` holds the token
/// `ARGV[1]`, writes `ARGV[2]` at `KEYS[1]` for `ARGV[3]` seconds and
/// deletes the lock, and returns 1 when it did, 0 otherwise.
const String _releaseAfter = '''
if redis.call("GET", KEYS[2]) == ARGV[1] then
  redis.call("SET", KEYS[1], ARGV[2], "EX", ARGV[3])
  redis.call("DEL", KEYS[2])
  return 1
end
return 0''';

/// The Lua script that sets the lock at `KEYS[1]` to the token `ARGV[1]`
/// for `ARGV[2]` milliseconds when it is free, and returns 1 when it did or
/// when the lock already holds that token, 0 otherwise.
const String _claimOrKeep = '''
if redis.call("SET", KEYS[1], ARGV[1], "NX", "PX", ARGV[2]) then
  return 1
end
if redis.call("GET", KEYS[1]) == ARGV[1] then
  return 1
end
return 0''';

/// The prefixes a store accepts: at most 16 lowercase letters, digits or
/// dashes, the shape of the `prefix` of `QUEUE_URL`.
final RegExp _prefixShape = RegExp(r'^[a-z0-9-]{0,16}$');

/// The [CacheStore] of the server, on Valkey.
///
/// Every key this store reads or writes starts with [prefix], so that two
/// projects, or two environments of one, share a Valkey database without
/// sharing a cache entry, a lock or a mark: the cache, the cron and the
/// mail all go through the store of `CacheCapability.open`, and a key of
/// one project is never a key of another.
///
/// Lifetimes are whole seconds, rounded up, because `SET ... EX` takes
/// seconds and a lifetime of a second and a half would otherwise fail every
/// write. Deletion uses `UNLINK`, which frees memory on a background thread
/// instead of holding Valkey's single thread for a large batch. A lock is
/// released by a script that checks the token and deletes in one step, so a
/// holder whose lease ran out cannot free a lock someone else now holds,
/// and extended by a script of the same shape, so it cannot extend one.
/// [releaseAfter] writes a computed value and releases its lock in one
/// script, which touches two keys: a Valkey cluster runs it only when both
/// share a slot, as the entry and the lock of a cache do through their hash
/// tag. Every other command touches one key, so that a batch spread over
/// several slots is never refused.
///
/// ```dart
/// CacheStore.use(ValkeyCacheStore(Valkey.client, prefix: 'staging-'));
/// ```
final class ValkeyCacheStore implements CacheStore {
  /// A store on `client`, whose keys all start with [prefix].
  ///
  /// Throws an [ArgumentError] for a [prefix] longer than 16 characters or
  /// with anything but lowercase letters, digits or dashes.
  ValkeyCacheStore(this._client, {this.prefix = ''}) {
    if (!_prefixShape.hasMatch(prefix)) {
      throw ArgumentError.value(
        prefix,
        'prefix',
        'is not at most 16 lowercase letters, digits or dashes',
      );
    }
  }

  /// The Valkey client every command of this store goes through.
  final ValkeyClient _client;

  /// What every key of this store starts with in Valkey, empty for none.
  final String prefix;

  /// The key [key] names in Valkey, with [prefix] in front.
  String _named(String key) => '$prefix$key';

  @override
  Future<String?> get(String key) async =>
      await _client.command(['GET', _named(key)]) as String?;

  /// Sends one `GET` per key, pipelined, rather than one `MGET`: the keys
  /// of a batch sit in different slots of a Valkey cluster, which refuses an
  /// `MGET` across slots, while a command of one key goes to the node that
  /// holds it. On a single server the batch still costs one round trip.
  @override
  Future<List<String?>> getMany(List<String> keys) async {
    if (keys.isEmpty) return const [];
    final replies = await _client.pipeline([
      for (final key in keys) ['GET', _named(key)],
    ]);
    return replies.cast<String?>();
  }

  @override
  Future<void> set(String key, String value, Duration ttl) =>
      _client.command(['SET', _named(key), value, 'EX', ttl.wholeSeconds]);

  @override
  Future<void> setMany(List<CacheWrite> entries) => _client.pipeline([
    for (final (key, value, ttl) in entries)
      ['SET', _named(key), value, 'EX', ttl.wholeSeconds],
  ]);

  /// Runs [_releaseAfter], one script, so that nothing removes the lock
  /// between its check and the write, and a miss costs three round trips
  /// rather than four.
  @override
  Future<bool> releaseAfter(CacheWrite write, String key, String token) async {
    final (entryKey, value, ttl) = write;
    return await _client.command([
          'EVAL',
          _releaseAfter,
          2,
          _named(entryKey),
          _named(key),
          token,
          value,
          ttl.wholeSeconds,
        ]) ==
        1;
  }

  /// Sends one `UNLINK` per key, pipelined and in the order of [keys], for
  /// the reason [getMany] gives: the cache removes the lock of a key right
  /// before its entry, and the order of a pipeline holds on the node that
  /// has both.
  @override
  Future<void> delete(List<String> keys) async {
    if (keys.isEmpty) return;
    await _client.pipeline([
      for (final key in keys) ['UNLINK', _named(key)],
    ]);
  }

  @override
  Future<bool> claim(String key, String token, Duration hold) async =>
      await _client.command([
        'SET',
        _named(key),
        token,
        'NX',
        'PX',
        hold.inMilliseconds,
      ]) ==
      'OK';

  /// Takes the lock at [key] for [hold] under [token] when it is free, and
  /// answers true as well when [token] already holds it, without changing
  /// its expiry.
  ///
  /// A unique gate of the queues claims its key under the identifier of the
  /// job, so that the same job let through once, then sent again because
  /// the relay turn that sent it rolled back, is not dropped as a duplicate
  /// of itself, while any other job still is. One script takes the lock and
  /// reads it, so that a lock expiring between the two never drops the job.
  ///
  /// ```dart
  /// await store.claimOrKeep('q:unique:reminders:42', jobId, hold); // true
  /// await store.claimOrKeep('q:unique:reminders:42', jobId, hold); // true
  /// await store.claimOrKeep('q:unique:reminders:42', otherId, hold); // false
  /// ```
  Future<bool> claimOrKeep(String key, String token, Duration hold) async =>
      await _client.command([
        'EVAL',
        _claimOrKeep,
        1,
        _named(key),
        token,
        hold.inMilliseconds,
      ]) ==
      1;

  @override
  Future<bool> release(String key, String token) async =>
      await _client.command(['EVAL', _release, 1, _named(key), token]) == 1;

  @override
  Future<bool> extend(String key, String token, Duration hold) async =>
      await _client.command([
        'EVAL',
        _extend,
        1,
        _named(key),
        token,
        hold.inMilliseconds,
      ]) ==
      1;
}
