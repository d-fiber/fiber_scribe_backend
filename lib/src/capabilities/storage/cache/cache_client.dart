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

import 'dart:async';
import 'dart:math';

import 'package:scribe/src/capabilities/shared/declaration_seal.dart';
import 'package:scribe/src/capabilities/storage/cache/cache_capability.dart';
import 'package:scribe/src/capabilities/storage/cache/cache_entry.dart';
import 'package:scribe/src/capabilities/storage/cache/cache_store.dart';
import 'package:scribe/src/capabilities/storage/cache/distributed_lock.dart';
import 'package:scribe/src/capabilities/storage/cache/stampede/early_refresh.dart';
import 'package:scribe/src/capabilities/storage/cache/stampede/local_flight.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/models/json_model.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/identifier.dart';

part 'stampede/cache_fill.dart';

/// The log every cache writes its store failures to.
const Logger _log = Logger('cache');

/// The shape of a namespace: lower-case letters, digits, `:`, `_` and `-`,
/// up to a hundred characters, starting with a letter or a digit.
final RegExp _namespaceShape = RegExp(r'^[a-z0-9][a-z0-9:_-]{0,99}$');

/// A shared cache: one namespace, one model, one lifetime.
///
/// A value that costs a query or a call to compute is kept in the store of
/// [CacheStore.current], Valkey in production, so that every instance reads
/// it instead of computing it again. A cache is an optimisation, never a
/// dependency: when the store fails a read, the failure is logged as a
/// warning and the call behaves as a miss, so the source answers instead.
/// A write or an invalidation that fails throws: a [delete] that failed in
/// silence after the source changed would leave the old value served for
/// the rest of its lifetime.
///
/// Beyond `get` and `set`, each mechanism answers a problem met under load:
///
/// - an entry lives under `c:{<namespace>/<id>}`, never `<namespace>:<id>`,
///   since a namespace may itself hold colons, and the store puts the
///   prefix of the project before it (`CacheCapability.open`);
/// - [clear] empties a namespace in one write, whatever its size: each
///   entry carries the generation of its namespace it was written in, and
///   a clear draws a new one, so that every older entry reads as a miss;
/// - every lifetime gets 0 to 10 % on top, so that entries written in the
///   same second do not all expire in the same second;
/// - [upsert] runs one computation per key for this process and, through a
///   lock held `CacheCapability.lockHold`, one for the whole fleet: the
///   other instances wait for its value instead of computing it again,
///   unless it takes longer than that;
/// - an entry close to its expiry is recomputed by a reader drawn at random
///   while the old value keeps being served, so nobody waits for an expiry
///   ([refreshesEarly]).
///
/// A value is a [JsonModel]: it is stored as its `toJson()` and read back
/// by `Models.read`, which the generated server fills with every model of
/// `lib/`, so a cache needs no code to encode or decode. A list or a count
/// is kept in a model that wraps it. An entry its model can no longer read,
/// written before a deploy that changed the model, is a miss.
///
/// A project declares it as a top-level function annotated `@cache`, whose
/// name, in kebab case, names the namespace, and which configures a
/// [CacheClientBuilder] by cascade: the generator of `scribe_cli` writes
/// `Cache.profiles` in `lib/gen/capabilities/cache.dart`, typed by the
/// return of the function, so a route reads and writes entries and cannot
/// change the lifetime. Declaring a cache opens nothing; the store is read
/// at each call, and `CacheCapability.open` makes Valkey that store.
///
/// ```dart
/// @cache
/// CacheClient<Profile> profiles(CacheClientBuilder<Profile> c) => c
///   ..lifetime(const Duration(minutes: 5));
///
/// final profile = await Cache.profiles.upsert(id, () => loadProfile(id));
/// ```
final class CacheClient<T extends JsonModel> {
  /// A cache of the namespace [key], which only [CacheClientBuilder.new]
  /// builds.
  ///
  /// Throws an [ArgumentError] when [key] is not lower-case letters,
  /// digits, `:`, `_` or `-`, up to a hundred characters.
  CacheClient._(this.key) {
    if (!_namespaceShape.hasMatch(key)) {
      throw ArgumentError.value(key, 'key', 'is not a cache namespace');
    }
  }

  /// The computations of this process, shared by every cache.
  static final LocalFlight _flight = LocalFlight();

  /// The source of the extra part of each lifetime, which needs no security.
  static final Random _random = Random();

  /// How long the generation of a namespace lives once drawn, ten years.
  ///
  /// The generation is read with every entry, so it stays among the most
  /// used keys and an eviction by recency or frequency reaches the entries
  /// first. A generation lost anyway makes every entry of its namespace a
  /// miss, never a stale hit, so a shorter life would only empty the
  /// namespace at once each time it ran out.
  static const Duration _generationLife = Duration(days: 3650);

  /// The namespace of every key of this cache.
  final String key;

  /// The lifetime of [CacheClientBuilder.lifetime], or null while
  /// unwritten.
  Duration? _ttl;

  /// The eagerness of [CacheClientBuilder.earlyRefresh], or null while
  /// unwritten.
  double? _beta;

  /// The guard that refuses a setting given twice, or once this cache
  /// served a call.
  late final DeclarationSeal _seal = DeclarationSeal(
    'cache',
    key,
    sealed: 'is in use',
  );

  /// The lifetime of an entry, before jitter.
  Duration get ttl => _ttl ?? CacheCapability.defaultTtl;

  /// How eagerly entries are refreshed before they expire.
  double get beta => _beta ?? 1;

  /// The store key of the entry of [id], `c:{<namespace>/<id>}`, which
  /// seals the settings of this cache.
  ///
  /// The letter in front keeps the entries, the locks and the generations
  /// apart: a `c:` key never meets an `l:` or a `g:` one, whatever the
  /// namespace and the id, and none meets a key of the cron or of the mail,
  /// whose first word is longer. The braces are the hash tag of a Valkey
  /// cluster: the entry and its lock ([_lockKeyOf]) hash on the same text,
  /// so they share a slot and the script of [CacheStore.releaseAfter] may
  /// touch both, while two ids still spread over the whole cluster. An id
  /// holding braces itself keeps the two keys together, since both cut the
  /// tag at the same first closing brace.
  String _keyOf(String id) {
    _seal.seal();
    return 'c:{$key/$id}';
  }

  /// The key of the lock an [upsert] of [id] holds while it computes,
  /// `l:{<namespace>/<id>}`, in the slot of the entry of [id].
  String _lockKeyOf(String id) => 'l:{$key/$id}';

  /// The key that holds the generation of this namespace, `g:<namespace>`.
  String get _generationKey {
    _seal.seal();
    return 'g:$key';
  }

  /// The lock an [upsert] of [id] holds while it computes.
  DistributedLock _lockOf(String id) =>
      DistributedLock(_lockKeyOf(id), hold: CacheCapability.lockHold);

  /// The value under [id], or `null` on a miss.
  ///
  /// The entry and the generation of this namespace are read together, in
  /// one round trip.
  Future<T?> get(String id) async {
    final (_, entry) = await _read(id);
    return entry == null ? null : _decode(entry.value);
  }

  /// The values under [ids], in order, in one round trip.
  Future<List<T?>> getMany(List<String> ids) async {
    final List<String?> texts;
    try {
      texts = await CacheStore.current.getMany([
        _generationKey,
        for (final id in ids) _keyOf(id),
      ]);
    } on Exception catch (error) {
      _failed('read', error);
      return List.filled(ids.length, null);
    }
    final generation = texts.first;
    return [
      for (final text in texts.skip(1))
        switch (_served(text, generation)) {
          null => null,
          final entry => _decode(entry.value),
        },
    ];
  }

  /// Stores [value] under [id].
  ///
  /// The lock of [id] is removed first, so that an [upsert] computing [id]
  /// from what the source held before cannot write its value over this one.
  /// It costs two round trips. Throws what the store throws: a write that
  /// failed leaves the previous value in place, so the caller has to learn
  /// of it.
  Future<void> set(String id, T value) => setMany({id: value});

  /// Stores every value of [values], in two round trips whatever their
  /// number: the locks are removed while the generation of this namespace
  /// is read, then the values are written in that generation.
  ///
  /// Throws what the store throws, as [set] does.
  Future<void> setMany(Map<String, T> values) async {
    final store = CacheStore.current;
    final [generation as String, _] = await Future.wait<Object?>([
      _generation(null),
      store.delete([for (final id in values.keys) _lockKeyOf(id)]),
    ]);
    await store.setMany([
      for (final MapEntry(key: id, :value) in values.entries)
        _entry(_keyOf(id), value, Duration.zero, generation),
    ]);
  }

  /// Removes the entry under [id].
  ///
  /// Throws what the store throws, as [deleteMany] does.
  Future<void> delete(String id) => deleteMany([id]);

  /// Removes the entries under [ids].
  ///
  /// A route removes the entries a write made stale, right after the write.
  /// The lock of each id goes with its entry, before it, so that an
  /// [upsert] that read the source before the write cannot put its stale
  /// value back once the removal is done.
  ///
  /// The failure of the store is thrown, never logged and swallowed: a
  /// removal that failed in silence would leave the stale value served
  /// until it expires, up to the whole lifetime of this cache, while a
  /// thrown one makes the route answer an error its client retries.
  ///
  /// ```dart
  /// await todos.update(todo);
  /// await Cache.stats.delete(todo.ownerId);
  /// ```
  Future<void> deleteMany(List<String> ids) => CacheStore.current.delete([
    for (final id in ids) ...[_lockKeyOf(id), _keyOf(id)],
  ]);

  /// The value under [id], computed by [compute] and stored on a miss.
  ///
  /// One computation runs per key at a time across the fleet, as long as it
  /// lasts less than `CacheCapability.lockHold`: a caller on another instance
  /// waits up to that long for its value, and computes only when the lock frees
  /// without a value or expires. An entry near its expiry is refreshed in the
  /// background by a reader drawn at random, while the current value is
  /// answered. A failure of [compute] propagates; a failure of the store does
  /// not, and the value computed is then answered without being kept.
  ///
  /// A value computed while the entry of [id] was removed or set, by
  /// [deleteMany], [set] or [clear], is answered to this caller but not
  /// written: it was read from the source before the change.
  Future<T> upsert(String id, Future<T> Function() compute) async {
    final (generation, entry) = await _read(id);
    final cached = entry == null ? null : _decode(entry.value);
    if (entry != null && cached != null) {
      final due = refreshesEarly(
        now: Clock.now(),
        expiresAt: entry.expiresAt,
        cost: entry.cost,
        beta: beta,
      );
      if (due) unawaited(_refresh(id, generation, compute));
      return cached;
    }
    return _flight.run(_keyOf(id), () => _fill(id, generation, compute));
  }

  /// Removes every entry of this namespace, in one write whatever its size.
  ///
  /// A new generation is drawn for the namespace, and every entry written
  /// in an older one reads as a miss from then on, including the value of
  /// an [upsert] that was computing during the clear. Nothing is walked,
  /// so a clear costs the same on a namespace of ten entries or ten
  /// million, and touches nothing outside this namespace and this project.
  /// The old entries stay in the store, unread, until their lifetime ends.
  ///
  /// Throws what the store throws, as [deleteMany] does.
  ///
  /// ```dart
  /// await Cache.stats.clear();
  /// ```
  Future<void> clear() => CacheStore.current.set(
    _generationKey,
    Identifier.next(),
    _generationLife,
  );

  /// The generation of this namespace and the entry under [id] it still
  /// serves, read in one round trip.
  ///
  /// A miss has a null entry, a namespace that has no generation yet a
  /// null generation, and a failure of the store, which is logged, both.
  Future<(String?, CacheEntry?)> _read(String id) async {
    try {
      final texts = await CacheStore.current.getMany([
        _generationKey,
        _keyOf(id),
      ]);
      return (texts[0], _served(texts[1], texts[0]));
    } on Exception catch (error) {
      _failed('read', error);
      return (null, null);
    }
  }

  /// The generation of this namespace: [seen] when a read just found one,
  /// otherwise the one in the store, drawn and written first when there is
  /// none.
  ///
  /// Two instances drawing at once agree, since only the first claim of the
  /// key writes and the other one reads it back. Throws what the store
  /// throws.
  Future<String> _generation(String? seen) async {
    if (seen != null) return seen;
    final store = CacheStore.current;
    if (await store.get(_generationKey) case final stored?) return stored;
    final drawn = Identifier.next();
    if (await store.claim(_generationKey, drawn, _generationLife)) return drawn;
    return await store.get(_generationKey) ?? drawn;
  }

  /// The entry [text] encodes as this cache serves it now, while its
  /// namespace is in [generation], or null when it is no entry, has
  /// expired or belongs to another generation.
  CacheEntry? _served(String? text, String? generation) => CacheEntry.decode(
    text,
  )?.servedAt(Clock.now(), ttl: ttl, current: generation);

  /// The write of [value] under [storeKey], in [generation], its lifetime
  /// being [ttl] and up to a tenth more, drawn at random.
  CacheWrite _entry(
    String storeKey,
    T value,
    Duration cost,
    String generation,
  ) {
    final lifetime = ttl + ttl * (_random.nextDouble() * 0.1);
    final entry = CacheEntry(
      value.toJson(),
      Clock.now().add(lifetime),
      cost,
      generation,
    );
    return (storeKey, entry.encode(), lifetime);
  }

  /// The model [json] holds, or null when its model cannot read it, which
  /// is logged: an entry written before a deploy that changed the model is
  /// a miss, not a failure of the call.
  T? _decode(Object? json) {
    try {
      return Models.read<T>(json);
    } on FormatException catch (error) {
      _log.warning(
        'cache entry unreadable, answering as a miss',
        fields: {'cache_key': key, 'reason': error.message},
      );
      return null;
    }
  }

  /// Logs as a warning that the store failed [operation] with [error].
  void _failed(String operation, Object error) => _log.warning(
    'cache store failed, answering as a miss',
    fields: {'cache_key': key, 'operation': operation, 'reason': '$error'},
  );
}

/// The settings of a cache, which its declaration writes by cascade before
/// the cache serves its first call.
///
/// A lifetime belongs to the declaration of a cache, written once where the
/// namespace is named, not to the route that reads an entry: a route that
/// changed it would change it for every instance and every other route. The
/// declaring function receives this builder and returns it as the
/// [CacheClient] it is, so the member the generator writes, typed by that
/// return, offers the reads and the writes and none of the settings.
///
/// The generated code builds it with the namespace only, and the function
/// calls [lifetime] and [earlyRefresh], each at most once. A setting given
/// twice, or once the cache served a call, is refused.
///
/// ```dart
/// @cache
/// CacheClient<Profile> profiles(CacheClientBuilder<Profile> c) => c
///   ..lifetime(const Duration(minutes: 5))
///   ..earlyRefresh(2);
/// ```
final class CacheClientBuilder<T extends JsonModel> extends CacheClient<T> {
  /// The settings of the cache of the namespace [key], which the generated
  /// code passes.
  ///
  /// Throws an [ArgumentError] when [key] is not lower-case letters,
  /// digits, `:`, `_` or `-`, up to a hundred characters.
  CacheClientBuilder(super.key) : super._();

  /// Keeps each entry [ttl], `CacheCapability.defaultTtl` without this
  /// call.
  ///
  /// ```dart
  /// c..lifetime(const Duration(minutes: 5));
  /// ```
  ///
  /// Throws an [ArgumentError] for a lifetime under a second, a
  /// [DuplicateDeclarationError] for a second one, and a [StateError] once
  /// this cache served a call.
  void lifetime(Duration ttl) {
    _seal.check('lifetime', _ttl);
    if (ttl < const Duration(seconds: 1)) {
      throw ArgumentError.value(ttl, 'ttl', 'must be at least a second');
    }
    _ttl = ttl;
  }

  /// Tunes how eagerly an entry close to its expiry is recomputed, by
  /// [beta]: 1 without this call, more to recompute earlier, zero to never
  /// recompute before the expiry.
  ///
  /// ```dart
  /// c..earlyRefresh(0);
  /// ```
  ///
  /// Throws an [ArgumentError] for a negative [beta], a
  /// [DuplicateDeclarationError] for a second one, and a [StateError] once
  /// this cache served a call.
  void earlyRefresh(double beta) {
    _seal.check('early refresh', _beta);
    if (beta < 0) throw ArgumentError.value(beta, 'beta', 'is negative');
    _beta = beta;
  }
}
