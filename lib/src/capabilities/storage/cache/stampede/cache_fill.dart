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

part of '../cache_client.dart';

/// What a try to take the fleet-wide lock of a key found.
enum _Claim {
  /// This caller holds the lock, and releases it once it has computed.
  held,

  /// Another caller holds it, and this one waits for its value.
  taken,

  /// The store failed, which is logged: the caller computes without the
  /// lock, since a cache never blocks a call on its store.
  storeDown,
}

/// How a cache computes a missing or ageing value once for the whole fleet:
/// the lock, the wait for another instance's value, and the refresh in the
/// background.
///
/// It lives apart from [CacheClient] because it is the one part of the cache
/// that coordinates instances; [CacheClient.upsert] is its only caller, and
/// an extension keeps the private members of the cache in reach.
///
/// Only the holder of the lock of a key writes a value it computed, and only
/// while it still holds that lock ([DistributedLock.releaseAfter]). A
/// computation reads the source, and the source may change before the value
/// lands: the write that changed it then removes the lock with the entry
/// ([CacheClient.deleteMany], [CacheClient.set]), so the late value is
/// dropped instead of putting back what the source held before. The lock is
/// the version of the key that the write is checked against.
extension _Fill<T extends JsonModel> on CacheClient<T> {
  /// How long a caller that did not get the lock waits between two looks at
  /// the store.
  static const Duration _pollEvery = Duration(milliseconds: 50);

  /// How often a holder extends its lock while it computes, twice per
  /// [CacheCapability.lockHold], so that a computation longer than the hold
  /// keeps its lock and can still write its value.
  static final Duration _extendEvery = CacheCapability.lockHold ~/ 2;

  /// How long a holder keeps extending its lock while it computes, one
  /// minute, after which the lock runs out within [CacheCapability.lockHold].
  ///
  /// A computation that hangs, a source that never answers, would otherwise
  /// hold the lock for as long as the process lives: every other caller
  /// would wait [CacheCapability.lockHold], compute without the lock and
  /// write nothing, and the key would never be cached again. Past this
  /// span, the next caller takes the lock, and the value the late holder
  /// answers is not written, since its lock is no longer its own.
  static const Duration _longestHold = Duration(minutes: 1);

  /// The value under [id], computed by this instance only when no other one
  /// is computing it.
  ///
  /// A caller that does not get the lock looks every [_pollEvery] for the
  /// value the holder writes, and tries the lock again each time: it
  /// computes itself, holding the lock, once the lock is free because the
  /// holder finished without writing or died. After
  /// [CacheCapability.lockHold] without a value, or when the store fails,
  /// it computes without the lock and answers its value without writing
  /// it, since a value written without the lock could land after a removal
  /// it never saw. A computation shorter than [CacheCapability.lockHold]
  /// therefore runs once across the fleet.
  ///
  /// The holder writes the value and gives the lock back in one step, so
  /// that a miss costs three round trips to Valkey rather than four: the
  /// read, the lock, then the write and the release together.
  ///
  /// The value is written in the generation of the namespace read last
  /// before the computation, [seen] or a later one, so that a clear during
  /// the computation leaves it a miss.
  Future<T> _fill(String id, String? seen, Future<T> Function() compute) async {
    final lock = _lockOf(id);
    final waited = Stopwatch()..start();
    var generation = seen;
    var claim = await _claim(lock);
    while (claim == _Claim.taken && waited.elapsed < CacheCapability.lockHold) {
      await Future<void>.delayed(_pollEvery);
      final (current, entry) = await _read(id);
      generation = current ?? generation;
      if (entry != null) {
        if (_decode(entry.value) case final value?) return value;
      }
      claim = await _claim(lock);
    }
    if (claim != _Claim.held) return compute();
    return _computeHeld(id, generation, lock, compute);
  }

  /// The value [compute] answers under [lock], which this caller holds,
  /// written under [id] in the generation [seen], or the one of the store
  /// when [seen] is null, with the time it took, when the lock is still
  /// this caller's once it is done.
  ///
  /// The generation is settled before [compute] starts, since a clear after
  /// that point must win over the value. The lock is extended every
  /// [_extendEvery] while [compute] runs, for [_longestHold] at most on the
  /// clock of the cache. A computation that fails gives
  /// the lock back before its error is thrown; a store that fails the
  /// generation or the write is logged, and the value is answered all the
  /// same, unwritten.
  Future<T> _computeHeld(
    String id,
    String? seen,
    DistributedLock lock,
    Future<T> Function() compute,
  ) async {
    final String generation;
    try {
      generation = await _generation(seen);
    } on Exception catch (error) {
      _failed('generation', error);
      await _unlock(lock);
      return compute();
    }
    final started = Clock.now();
    final lease = Timer.periodic(_extendEvery, (timer) {
      if (Clock.now().difference(started) > _longestHold) {
        timer.cancel();
      } else {
        unawaited(_extend(lock));
      }
    });
    final T value;
    try {
      value = await compute();
    } on Object {
      lease.cancel();
      await _unlock(lock);
      rethrow;
    }
    lease.cancel();
    try {
      await lock.releaseAfter(
        _entry(_keyOf(id), value, Clock.now().difference(started), generation),
      );
    } on Exception catch (error) {
      _failed('write', error);
    }
    return value;
  }

  /// Extends [lock] while its holder computes, logging a failure of the
  /// store instead of throwing it out of a timer.
  Future<void> _extend(DistributedLock lock) async {
    try {
      await lock.extend();
    } on Exception catch (error) {
      _failed('extend', error);
    }
  }

  /// Gives [lock] back after a computation that failed, logging a failure
  /// of the store instead of throwing it over the failure of the
  /// computation.
  Future<void> _unlock(DistributedLock lock) async {
    try {
      await lock.release();
    } on Exception catch (error) {
      _failed('unlock', error);
    }
  }

  /// What a try to take [lock] found; a failure of the store is logged.
  Future<_Claim> _claim(DistributedLock lock) async {
    try {
      return await lock.claim() ? _Claim.held : _Claim.taken;
    } on Exception catch (error) {
      _failed('lock', error);
      return _Claim.storeDown;
    }
  }

  /// Recomputes the entry under [id], read in the generation [seen], in the
  /// background, once per process and only while this caller holds its
  /// lock, logging a failure instead of throwing it, since the current value
  /// is still served.
  ///
  /// A lock another caller holds means the key is already being computed,
  /// so this refresh does nothing.
  Future<void> _refresh(
    String id,
    String? seen,
    Future<T> Function() compute,
  ) async {
    try {
      await CacheClient._flight.run('${_keyOf(id)}#refresh', () async {
        final lock = _lockOf(id);
        if (await _claim(lock) != _Claim.held) return;
        await _computeHeld(id, seen, lock, compute);
      });
    } on Object catch (error) {
      _log.warning(
        'early refresh failed, the current value is still served',
        fields: {'cache_key': key, 'reason': '$error'},
      );
    }
  }
}
