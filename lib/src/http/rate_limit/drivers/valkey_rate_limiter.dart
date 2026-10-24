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

import 'package:engine/services.dart' show ValkeyRateLimits, ValkeyRateVerdict;
import 'package:scribe/src/clients/valkey/connection/valkey_client.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';
import 'package:scribe/src/http/rate_limit/drivers/block_cache.dart';
import 'package:scribe/src/http/rate_limit/drivers/local_rate_limiter.dart';
import 'package:scribe/src/http/rate_limit/drivers/rate_limit_driver.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limit.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// Writes when Valkey stops and starts counting again.
const Logger _log = Logger('rate_limit');

/// Counts calls against limits in Valkey, shared by every instance.
///
/// A limit has to hold across every instance of the server, so the count
/// lives in Valkey, and the code that knows what it counts gives the bucket.
/// Each bucket is one key, `<prefix>rl:<key>:<bucket>`, after the `prefix`
/// of the address of the client, so that two projects, or the staging and
/// the production of one, that share a Valkey database never count each
/// other's calls.
/// `RateLimiter.open` builds one on `Valkey.client` and puts [hit], [peek]
/// and [refund] in `RateLimiter.port`, `RateLimiter.peekPort` and
/// `RateLimiter.refundPort`.
///
/// It never asks who is calling: the bucket is what the caller of [hit]
/// gives, an account, an address, a digest of an email, so the decision of
/// what is counted stays with the code that knows. The script is sent by
/// its SHA-1 (`EVALSHA`), and sent whole only the first time Valkey does not
/// know it, so a call costs a few dozen bytes on the wire. The scripts, the
/// key and the reading of their reply are written once in Rust by the
/// services of `scribe/core` (`ValkeyRateLimits`), shared with a TypeScript
/// server, and each count is one call of the services.
///
/// A bucket Valkey has blocked is refused by this instance until the block
/// ends, without asking Valkey again. When Valkey fails, it is left alone for
/// [outagePause], then a single call probes it while the others keep being
/// answered without it: a limit that fails open counts on this instance
/// meanwhile, and one that fails closed refuses for its penalty.
///
/// A caller counts with [hit] and reads the decision, and gives the call
/// back with [refund] when only a failure should stay counted; [peek] says
/// whether the next call would pass without counting it.
///
/// ```dart
/// final limiter = ValkeyRateLimiter(Valkey.client);
/// const limit = RateLimit(
///   key: 'ping',
///   limit: 10,
///   window: Duration(minutes: 1),
/// );
/// final decision = await limiter.hit(limit, 'account:42');
/// if (decision case Limited(:final retryAfter)) print(retryAfter);
/// ```
final class ValkeyRateLimiter implements RateLimitDriver {
  /// A limiter that counts on the given Valkey client, under the `prefix`
  /// of its address.
  ValkeyRateLimiter(ValkeyClient client)
    : _prefix = client.url.prefix,
      _scripts = ValkeyRateLimits(client);

  /// The longest bucket accepted, so that a caller cannot grow keys at will.
  static const int maxBucketLength = 200;

  /// How long Valkey is left alone after a failure, before one call tries it
  /// again.
  static const Duration outagePause = Duration(seconds: 1);

  /// The scripts of the limits, run by the services on the client this
  /// limiter was made with.
  final ValkeyRateLimits _scripts;

  /// What every key of this limiter starts with, the `prefix` of
  /// `VALKEY_URL`, so that two projects or two environments that share a
  /// Valkey database never share a bucket.
  final String _prefix;

  /// The buckets Valkey has blocked, refused here until their block ends.
  final BlockCache _blocks = BlockCache();

  /// The counts kept on this instance while Valkey is out, for the limits
  /// that fail open.
  final LocalRateLimiter _local = LocalRateLimiter();

  /// The monotonic clock [_pausedUntil] is read on.
  final Stopwatch _clock = Stopwatch()..start();

  /// When Valkey may be tried again, in microseconds on [_clock], or `null`
  /// while it answers.
  int? _pausedUntil;

  /// Whether one call is already trying Valkey again after an outage.
  bool _probing = false;

  /// Counts one call of [bucket] against [limit].
  ///
  /// When Valkey cannot be reached, the call is counted on this instance if
  /// [RateLimit.failOpen] says so, and refused for the penalty otherwise,
  /// by a [Limited.unavailable].
  /// Throws an [ArgumentError] when [bucket] is longer than
  /// [maxBucketLength], or when [RateLimit.check] refuses [limit].
  @override
  Future<RateDecision> hit(RateLimit limit, String bucket) async {
    final key = _key(limit, bucket);
    if (_blocks.remaining(key) case final left?) return Limited(left);
    final reply = await _ask(
      () => _scripts.hit(
        prefix: _prefix,
        limitKey: limit.key,
        bucket: bucket,
        limit: limit.limit,
        window: limit.window,
        penalty: limit.penalty,
        maxPenalty: limit.maxPenalty,
        strikeMemory: limit.strikeMemory,
      ),
    );
    if (reply == null) {
      return limit.failOpen
          ? _local.hit(limit, bucket)
          : Limited.unavailable(limit.penalty);
    }
    if (reply.allowed) return Allowed(reply.remaining);
    _blocks.block(key, reply.wait);
    return Limited(reply.wait);
  }

  /// The decision the next call of [bucket] under [limit] would meet,
  /// without counting it.
  ///
  /// A bucket is refused while blocked, and also once its allowance is
  /// spent: the next [hit] would be refused. A peek decides nothing that
  /// a concurrent call could change: requests sent at once all read the
  /// same allowance, so a limit that must hold counts with [hit] first, and
  /// gives back with [refund]. Throws as [hit] does.
  @override
  Future<RateDecision> peek(RateLimit limit, String bucket) async {
    final key = _key(limit, bucket);
    if (_blocks.remaining(key) case final left?) return Limited(left);
    final reply = await _ask(
      () => _scripts.peek(
        prefix: _prefix,
        limitKey: limit.key,
        bucket: bucket,
        limit: limit.limit,
        window: limit.window,
      ),
    );
    if (reply == null) {
      return limit.failOpen
          ? _local.peek(limit, bucket)
          : Limited.unavailable(limit.penalty);
    }
    return reply.allowed ? Allowed(reply.remaining) : Limited(reply.wait);
  }

  /// Gives back one call [hit] let through on [bucket] under [limit].
  ///
  /// When Valkey cannot be reached, a limit that fails open gives it back
  /// on this instance, and one that fails closed keeps it counted: losing a
  /// refund costs the caller one call, where losing a count would give an
  /// attacker one. Throws as [hit] does.
  @override
  Future<void> refund(RateLimit limit, String bucket) async {
    final key = _key(limit, bucket);
    if (_blocks.remaining(key) != null) return;
    final reply = await _ask(
      () => _scripts.refund(
        prefix: _prefix,
        limitKey: limit.key,
        bucket: bucket,
        limit: limit.limit,
        window: limit.window,
      ),
    );
    if (reply == null && limit.failOpen) _local.refund(limit, bucket);
  }

  /// The key of [bucket] under [limit], `<prefix>rl:<key>:<bucket>`, the
  /// one hash the scripts read and the key of its block on this instance,
  /// once both are checked, the limit by [RateLimit.check]; the services
  /// write the same key from the same parts.
  String _key(RateLimit limit, String bucket) {
    if (bucket.length > maxBucketLength) {
      throw ArgumentError.value(bucket.length, 'bucket', 'is too long');
    }
    limit.check();
    return '${_prefix}rl:${limit.key}:$bucket';
  }

  /// The verdict [ask] gets from Valkey, or `null` when Valkey is paused
  /// after an outage or fails now.
  ///
  /// Valkey is asked always while it answers, and after an outage only once
  /// [outagePause] is over, by a single call at a time, the probe. Only the
  /// probe ends the probing: a call sent before the outage that ends while
  /// the probe waits leaves it alone, or a second probe would start beside
  /// the first once the pause it renews is over.
  ///
  /// Any failure counts as an outage, a [ValkeyException] as much as a reply
  /// the services cannot read, so that a call is always answered and the
  /// probe after an outage always ends: a probe left open would keep every
  /// later call from asking Valkey again.
  Future<ValkeyRateVerdict?> _ask(
    Future<ValkeyRateVerdict> Function() ask,
  ) async {
    final pausedUntil = _pausedUntil;
    final probe = pausedUntil != null;
    if (probe && (_probing || _clock.elapsedMicroseconds < pausedUntil)) {
      return null;
    }
    if (probe) _probing = true;
    try {
      final verdict = await ask();
      _recovered();
      return verdict;
    } on Object catch (error) {
      _failed(error);
      return null;
    } finally {
      if (probe) _probing = false;
    }
  }

  /// Pauses Valkey for [outagePause], because of [error], saying so once
  /// per outage.
  void _failed(Object error) {
    if (_pausedUntil == null) {
      _log.warning(
        'rate limits cannot reach Valkey, counting on this instance',
        fields: {'reason': '$error'},
      );
    }
    _pausedUntil = _clock.elapsedMicroseconds + outagePause.inMicroseconds;
  }

  /// Ends an outage, if one was under way, and forgets what this instance
  /// counted meanwhile.
  void _recovered() {
    if (_pausedUntil == null) return;
    _pausedUntil = null;
    _local.clear();
    _log.info('rate limits reach Valkey again');
  }
}
