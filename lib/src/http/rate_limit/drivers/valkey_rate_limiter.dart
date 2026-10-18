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

import 'package:scribe/src/clients/valkey/connection/valkey_client.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';
import 'package:scribe/src/http/rate_limit/drivers/block_cache.dart';
import 'package:scribe/src/http/rate_limit/drivers/gcra_script.dart';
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
/// know it, so a call costs a few dozen bytes on the wire.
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
  ValkeyRateLimiter(this._client) : _prefix = _client.url.prefix;

  /// The longest bucket accepted, so that a caller cannot grow keys at will.
  static const int maxBucketLength = 200;

  /// How long Valkey is left alone after a failure, before one call tries it
  /// again.
  static const Duration outagePause = Duration(seconds: 1);

  /// The client the scripts run on.
  final ValkeyClient _client;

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
    final reply = await _ask(gcraScript, gcraScriptSha, key, [
      limit.limit,
      limit.window.inMilliseconds,
      limit.penalty.inMilliseconds,
      limit.maxPenalty.inMilliseconds,
      limit.strikeMemory.inMilliseconds,
    ]);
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
    final reply = await _ask(peekScript, peekScriptSha, key, [
      limit.limit,
      limit.window.inMilliseconds,
    ]);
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
    final reply = await _ask(refundScript, refundScriptSha, key, [
      limit.limit,
      limit.window.inMilliseconds,
    ]);
    if (reply == null && limit.failOpen) _local.refund(limit, bucket);
  }

  /// The key of [bucket] under [limit], `<prefix>rl:<key>:<bucket>`, the
  /// one hash the scripts read, once both are checked, the limit by
  /// [RateLimit.check].
  String _key(RateLimit limit, String bucket) {
    if (bucket.length > maxBucketLength) {
      throw ArgumentError.value(bucket.length, 'bucket', 'is too long');
    }
    limit.check();
    return '${_prefix}rl:${limit.key}:$bucket';
  }

  /// The reply of [script] on [key], or `null` when Valkey is paused after
  /// an outage or fails now.
  ///
  /// Any failure counts as an outage, a [ValkeyException] as much as a reply
  /// of a shape this limiter cannot read, so that a call is always answered
  /// and the probe after an outage always ends: a probe left open would keep
  /// every later call from asking Valkey again.
  Future<_Reply?> _ask(
    String script,
    String sha,
    String key,
    List<Object> arguments,
  ) async {
    if (!_mayAsk()) return null;
    try {
      final reply = _decode(await _evaluate(script, sha, key, arguments));
      _recovered();
      return reply;
    } on Object catch (error) {
      _failed(error);
      return null;
    } finally {
      _probing = false;
    }
  }

  /// Whether Valkey may be asked now: always while it answers, and after an
  /// outage only once [outagePause] is over, by a single call at a time.
  bool _mayAsk() {
    final pausedUntil = _pausedUntil;
    if (pausedUntil == null) return true;
    if (_probing || _clock.elapsedMicroseconds < pausedUntil) return false;
    return _probing = true;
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

  /// What the scripts answer, read from [reply]: allowed (1 or 0), calls
  /// left, milliseconds to wait.
  ///
  /// Throws a [FormatException], which says nothing of the reply itself,
  /// when [reply] is anything other than three integers.
  static _Reply _decode(Object? reply) => switch (reply) {
    [final int allowed, final int remaining, final int wait] => (
      allowed: allowed == 1,
      remaining: remaining,
      wait: Duration(milliseconds: wait),
    ),
    _ => throw const FormatException('Valkey answered an unreadable reply'),
  };

  /// The raw reply of [script] run on [key] with [arguments], sent by its
  /// [sha] and sent whole only when Valkey answers that it does not know it.
  ///
  /// Throws a [ValkeyException] when Valkey fails.
  Future<Object?> _evaluate(
    String script,
    String sha,
    String key,
    List<Object> arguments,
  ) async {
    try {
      return await _client.command(['EVALSHA', sha, 1, key, ...arguments]);
    } on ValkeyCommandFailure catch (failure) {
      if (!failure.message.startsWith('NOSCRIPT')) rethrow;
      return _client.command(['EVAL', script, 1, key, ...arguments]);
    }
  }
}

/// A decision of either script: whether the call passes, how many calls are
/// left when it does, and how long to wait when it does not.
typedef _Reply = ({bool allowed, int remaining, Duration wait});
