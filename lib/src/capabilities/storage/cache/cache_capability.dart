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
import 'package:scribe/src/capabilities/storage/cache/drivers/valkey_cache_store.dart';
import 'package:scribe/src/clients/valkey/valkey.dart';

/// The cache of the server: the store every `CacheClient` reads and
/// writes, and the settings they share.
///
/// A declared cache holds only its namespace and its lifetime, and reads
/// the store at each call, so that a test can swap the store without
/// touching the declarations. This class makes Valkey that store when the
/// server starts, and holds what every cache shares: the lifetime of an
/// entry when the cache does not say, and how long a computation holds the
/// lock of its key.
///
/// A project calls none of it: the generated server calls [open] right
/// after `Valkey.open`, and a test that runs without Valkey gives a
/// `MemoryCacheStore` to [CacheStore.use].
///
/// ```dart
/// await Valkey.open(environment.get<String>('VALKEY_URL'));
/// CacheCapability.open();
/// ```
abstract final class CacheCapability {
  /// Makes a [ValkeyCacheStore] on `Valkey.client`, whose keys all start
  /// with [prefix], the store of every cache, every shared lock and every
  /// mark of the mail.
  ///
  /// Two projects on one Valkey database each give their own [prefix], so
  /// that neither reads, clears nor locks a key of the other; the queues
  /// take theirs from `QUEUE_URL`, in the same shape. The generated server
  /// calls it right after `Valkey.open`, as it calls `RateLimiter.open`.
  /// Valkey does not do it itself, so that the client knows nothing of the
  /// cache built on it. A test that wants the real store opens Valkey, then
  /// calls it; one that does not gives a `MemoryCacheStore` to
  /// [CacheStore.use] instead.
  ///
  /// Throws an [ArgumentError] for a [prefix] that is not at most 16
  /// lowercase letters, digits or dashes, and a [StateError] before
  /// `Valkey.open`.
  ///
  /// ```dart
  /// CacheCapability.open(prefix: 'staging-');
  /// ```
  static void open({String prefix = ''}) =>
      CacheStore.use(ValkeyCacheStore(Valkey.client, prefix: prefix));

  /// The lifetime of an entry when the cache does not say: long, since a
  /// cache is correct at any lifetime and only its freshness changes.
  static const Duration defaultTtl = Duration(days: 15);

  /// How long a computation holds the fleet-wide lock of its key, which is
  /// also the longest another instance waits for its value.
  static const Duration lockHold = Duration(seconds: 5);
}
