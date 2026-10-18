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

import 'package:scribe/src/clients/valkey/valkey.dart';
import 'package:scribe/src/http/rate_limit/drivers/local_rate_limiter.dart';
import 'package:scribe/src/http/rate_limit/drivers/memory_rate_limiter.dart';
import 'package:scribe/src/http/rate_limit/drivers/rate_limit_driver.dart';
import 'package:scribe/src/http/rate_limit/drivers/valkey_rate_limiter.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limit.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The decision of the rate limiter on one call of `bucket` under `limit`.
///
/// The bucket says who is counted, such as `account:<id>` or `ip:<address>`,
/// and the limit's key says for what. Two ports have this shape:
/// [RateLimiter.port] counts the call, [RateLimiter.peekPort] only says
/// whether it would pass. [RateLimiter.open] and [RateLimiter.useMemory]
/// fill both from the `hit` and `peek` of one [RateLimitDriver], and
/// [RateLimiter.refundPort] from its `refund`.
typedef RateLimiterPort =
    Future<RateDecision> Function(RateLimit limit, String bucket);

/// Gives back one call that [RateLimiter.port] let through on `bucket`
/// under `limit`, the shape of [RateLimiter.refundPort].
typedef RateRefundPort = Future<void> Function(RateLimit limit, String bucket);

/// The rate limiter of the server, on the Valkey every instance shares.
///
/// A limit counted in the memory of each instance is multiplied by the
/// number of instances, so the server counts in Valkey. Routes read the
/// limiter through [port] and [peekPort], two functions rather than the
/// limiter itself, so that a test puts a memory limiter in their place;
/// [refundPort] gives back a call a limit of failures counted before it
/// knew the call would succeed.
///
/// The generated server calls [open] right after Valkey: it builds a
/// [ValkeyRateLimiter] on [Valkey.client] and fills both ports, and
/// [current] gives it to code that counts outside a route. A process that
/// never calls [open], a test or a server built by hand, counts in its own
/// memory with the same algorithm, a burst refilled over the window and a
/// block that doubles ([LocalRateLimiter]), so a route keeps its limit
/// without Valkey; [useMemory] puts a [MemoryRateLimiter] in its place for
/// a test that reads the counts.
///
/// ```dart
/// await Valkey.open(environment.get<String>('VALKEY_URL'));
/// RateLimiter.open();
/// await RateLimiter.current.hit(signInLimit, 'email:$digest');
/// ```
abstract final class RateLimiter {
  /// The limiter of the last [open], or null before it.
  static ValkeyRateLimiter? _limiter;

  /// The limiter, for code that counts outside a route, such as sign-in.
  ///
  /// Throws a [BindingError] before [open].
  static ValkeyRateLimiter get current =>
      _limiter ??
      (throw BindingError.byServer(
        'the rate limiter',
        testing: 'call RateLimiter.open',
      ));

  /// The counting port, null until [open] or a test sets it.
  static RateLimiterPort? _port;

  /// The peeking port, null until [open] or a test sets it.
  static RateLimiterPort? _peekPort;

  /// The refunding port, null until [open] or a test sets it.
  static RateRefundPort? _refundPort;

  /// The port that counts the calls of every route declaring a limit, and
  /// of every job of a queue declaring one.
  ///
  /// Every endpoint reads it at each call rather than holding [current], so
  /// a test can count in memory without Valkey. [open] sets it; setting
  /// `null` forgets it, which a test does when it ends. Before [open], it
  /// counts in the memory of the process ([LocalRateLimiter]).
  ///
  /// ```dart
  /// final limiter = MemoryRateLimiter();
  /// RateLimiter.port = limiter.hit;
  /// addTearDown(() => RateLimiter.port = null);
  /// ```
  static RateLimiterPort get port =>
      _port ?? (limit, bucket) async => _local.hit(limit, bucket);

  static set port(RateLimiterPort? port) => _port = port;

  /// The port asked, without counting, whether the next call of a bucket
  /// would pass.
  ///
  /// Code that only needs to know whether a call would be refused, such as
  /// a sign-in that checks before it hashes a password, asks it. [open]
  /// sets it next to [port]; before [open], it asks the memory of the
  /// process.
  ///
  /// ```dart
  /// final limiter = MemoryRateLimiter();
  /// RateLimiter.port = limiter.hit;
  /// RateLimiter.peekPort = limiter.peek;
  /// ```
  static RateLimiterPort get peekPort =>
      _peekPort ?? (limit, bucket) async => _local.peek(limit, bucket);

  static set peekPort(RateLimiterPort? port) => _peekPort = port;

  /// The port that gives back one call [port] counted, for a limit that
  /// bounds failures only.
  ///
  /// A peek before checking a password would let every attempt sent at
  /// once read the same allowance, so such a limit counts the attempt with
  /// [port] before it checks it, and gives the call back here once the
  /// attempt succeeds: a success costs nothing, and attempts in flight
  /// are bounded by the limit. [open] sets it next to [port]; before
  /// [open], it gives back in the memory of the process.
  ///
  /// ```dart
  /// if (await RateLimiter.port(limit, bucket) case Limited()) return;
  /// if (await check()) await RateLimiter.refundPort(limit, bucket);
  /// ```
  static RateRefundPort get refundPort =>
      _refundPort ?? (limit, bucket) async => _local.refund(limit, bucket);

  static set refundPort(RateRefundPort? port) => _refundPort = port;

  /// The limiter of a process that never called [open], built at its
  /// first use.
  static final LocalRateLimiter _local = LocalRateLimiter();

  /// Counts every call in a fresh [MemoryRateLimiter] from now on, and
  /// returns it, for a test that checks what a route counted.
  ///
  /// ```dart
  /// final limiter = RateLimiter.useMemory();
  /// // ... calls ...
  /// limiter.counts; // {TodoAdd:ip:127.0.0.1: 3}
  /// ```
  static MemoryRateLimiter useMemory() => _use(MemoryRateLimiter());

  /// Builds the limiter on `Valkey.client` and fills the three ports,
  /// so that every route is counted in Valkey, across the instances.
  static void open() => _limiter = _use(ValkeyRateLimiter(Valkey.client));

  /// Fills the three ports from [driver] together, so they always read the
  /// same counts, and returns it.
  static D _use<D extends RateLimitDriver>(D driver) {
    _port = (limit, bucket) async => driver.hit(limit, bucket);
    _peekPort = (limit, bucket) async => driver.peek(limit, bucket);
    _refundPort = (limit, bucket) async => driver.refund(limit, bucket);
    return driver;
  }
}
