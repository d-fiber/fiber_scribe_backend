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

import 'dart:convert';

import 'package:engine/kit.dart' show CacheText, cacheServedUntil;
import 'package:meta/meta.dart';

/// What the cache stores under a key: the value, when it expires, how long
/// it took to compute, and the generation of its namespace it was written
/// in.
///
/// The two numbers are what early refresh needs and cannot recover later.
/// An entry that says it has expired is a miss whatever the store still
/// holds: a store that lost its expirations, or a replica whose clock lags,
/// does not get to serve a stale value. An entry of another generation is
/// a miss too, which is how a clear of a whole namespace takes effect
/// without touching its entries. The text of an entry and when it is
/// served are written by the kit of `scribe/core` (`CacheText`,
/// `cacheServedUntil`), the same for a TypeScript instance reading the same
/// store.
@immutable
final class CacheEntry {
  /// An entry holding [value], expiring at [expiresAt], whose computation
  /// took [cost], written in the [generation] of its namespace.
  const CacheEntry(this.value, this.expiresAt, this.cost, this.generation);

  /// The entry [text] encodes, or `null` when it is not one, an entry
  /// written without a generation included.
  static CacheEntry? decode(String? text) {
    if (text == null) return null;
    final entry = CacheText.decode(text);
    if (entry == null) return null;
    return CacheEntry(
      jsonDecode(entry.valueJson),
      entry.expiresAt,
      entry.cost,
      entry.generation,
    );
  }

  /// The value, as the cache's codec encoded it.
  final Object? value;

  /// When the entry stops being served.
  final DateTime expiresAt;

  /// How long computing the value took, zero when it was not computed.
  final Duration cost;

  /// The random token that named the generation of the namespace when this
  /// entry was written.
  final String generation;

  /// This entry as a cache whose lifetime is [ttl] and whose namespace is
  /// in [current] generation serves it at [now]: itself, null once it has
  /// expired or when it belongs to another generation, or cut back to [ttl]
  /// from [now] when it claims more life than [ttl] and its tenth of jitter
  /// allow.
  ///
  /// The cut keeps an entry written by an older deploy with a longer
  /// lifetime from outliving the lifetime the cache has now. A [current]
  /// of null, a namespace without a generation yet, serves nothing.
  ///
  /// ```dart
  /// entry.servedAt(
  ///   Clock.now(),
  ///   ttl: const Duration(minutes: 5),
  ///   current: generation,
  /// );
  /// ```
  CacheEntry? servedAt(
    DateTime now, {
    required Duration ttl,
    required String? current,
  }) {
    final until = cacheServedUntil(
      expiresAt,
      now: now,
      ttl: ttl,
      generation: generation,
      current: current,
    );
    if (until == null) return null;
    return until == expiresAt
        ? this
        : CacheEntry(value, until, cost, generation);
  }

  /// This entry as stored.
  String encode() => CacheText(
    valueJson: jsonEncode(value),
    expiresAt: expiresAt,
    cost: cost,
    generation: generation,
  ).encode();
}
