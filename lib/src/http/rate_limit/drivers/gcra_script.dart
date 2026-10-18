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

import 'package:crypto/crypto.dart';

/// The Lua script that counts one call, run by Valkey in a single step.
///
/// It is the Generic Cell Rate Algorithm: one number per bucket, the
/// theoretical arrival time, at which the bucket would be empty had every
/// call come exactly on time. A call passes when that time is no further
/// than one window ahead, and pushes it one emission interval
/// (`window / limit`) further. The allowance refills continuously instead
/// of all at once, so refused callers are not invited back at the same
/// second, and a burst costs one stored number whatever its size, where a
/// sliding window would store one entry per call, growing under the very
/// attack it must stop.
///
/// The clock is Valkey's own (`TIME`, to the microsecond), so instances whose
/// clocks drift still agree on the window. A call over the limit blocks the
/// bucket for the penalty, doubled at each repeat offence within the strike
/// memory, up to the maximum; calls made while blocked are refused without
/// being counted, so insisting does not push the release further.
///
/// A bucket is one hash, so that the script touches a single key and runs
/// on a clustered Valkey too: `t` the arrival time, `b` the end of the
/// block, `s` the strikes and `e` the moment they are forgotten, all in
/// milliseconds on the Valkey clock. The key lives as long as its longest
/// field. Times are written with `%.17g`, since `tostring` keeps fourteen
/// digits, a tenth of a millisecond on today's clock, and that rounding
/// lets a bucket called a thousand times a second through more often than
/// its limit. The comparisons still allow a microsecond, the rounding of an
/// interval that is rarely a whole number of milliseconds.
///
/// Key: the bucket. Arguments: the limit, then the window, the penalty, the
/// maximum penalty and the strike memory, in milliseconds. Answer: allowed
/// (1 or 0), remaining calls, milliseconds to wait.
const String gcraScript = '''
local time = redis.call("TIME")
local now = tonumber(time[1]) * 1000 + tonumber(time[2]) / 1000
local limit = tonumber(ARGV[1])
local window = tonumber(ARGV[2])
local state = redis.call("HMGET", KEYS[1], "t", "b", "s", "e")
local blocked = tonumber(state[2]) or 0
if blocked > now then
  return {0, 0, math.ceil(blocked - now)}
end
local forgotten = tonumber(state[4]) or 0
local strikes = 0
if forgotten > now then
  strikes = tonumber(state[3]) or 0
end
local slack = 0.001
local interval = window / limit
local arrival = math.max(tonumber(state[1]) or 0, now)
local next_arrival = arrival + interval
if next_arrival - now <= window + slack then
  redis.call("HSET", KEYS[1], "t", string.format("%.17g", next_arrival))
  redis.call("PEXPIRE", KEYS[1], math.ceil(math.max(next_arrival, forgotten) - now))
  return {1, math.floor((window - (next_arrival - now)) / interval + slack), 0}
end
strikes = strikes + 1
local penalty = math.ceil(math.min(tonumber(ARGV[3]) * 2 ^ (strikes - 1), tonumber(ARGV[4])))
local memory = tonumber(ARGV[5])
redis.call("DEL", KEYS[1])
redis.call("HSET", KEYS[1],
  "b", string.format("%.17g", now + penalty),
  "s", strikes,
  "e", string.format("%.17g", now + memory))
redis.call("PEXPIRE", KEYS[1], math.max(penalty, memory))
return {0, 0, penalty}
''';

/// The SHA-1 of [gcraScript], under which Valkey caches it for `EVALSHA`.
final String gcraScriptSha = sha1.convert(utf8.encode(gcraScript)).toString();

/// The Lua script that tells whether the next call of a bucket would pass,
/// without counting it.
///
/// It reads what [gcraScript] writes, and writes nothing: a bucket is
/// refused while blocked, and also once its allowance is spent, since the
/// next [gcraScript] call would then be refused and start the block. Key:
/// the bucket. Arguments: the limit, then the window in milliseconds.
/// Answer: allowed (1 or 0), calls left, milliseconds to wait.
const String peekScript = '''
local time = redis.call("TIME")
local now = tonumber(time[1]) * 1000 + tonumber(time[2]) / 1000
local limit = tonumber(ARGV[1])
local window = tonumber(ARGV[2])
local state = redis.call("HMGET", KEYS[1], "t", "b")
local blocked = tonumber(state[2]) or 0
if blocked > now then
  return {0, 0, math.ceil(blocked - now)}
end
local slack = 0.001
local interval = window / limit
local arrival = math.max(tonumber(state[1]) or 0, now)
local next_arrival = arrival + interval
if next_arrival - now <= window + slack then
  return {1, math.floor((window - (arrival - now)) / interval + slack), 0}
end
return {0, 0, math.ceil(next_arrival - now - window)}
''';

/// The SHA-1 of [peekScript].
final String peekScriptSha = sha1.convert(utf8.encode(peekScript)).toString();

/// The Lua script that gives back one call [gcraScript] let through.
///
/// It takes one emission interval off the arrival time, and drops the field
/// once that time is past, which leaves the bucket as if the call had never
/// come. A bucket without an arrival time, never counted or blocked, is
/// left alone, so a refund never lifts a block. Key: the bucket. Arguments:
/// the limit, then the window in milliseconds. Answer: the three integers
/// of the other scripts, `{1, 0, 0}`, which the limiter does not read.
const String refundScript = '''
local time = redis.call("TIME")
local now = tonumber(time[1]) * 1000 + tonumber(time[2]) / 1000
local arrival = tonumber(redis.call("HGET", KEYS[1], "t"))
if arrival == nil or arrival <= now then
  return {1, 0, 0}
end
local back = arrival - tonumber(ARGV[2]) / tonumber(ARGV[1])
if back <= now then
  redis.call("HDEL", KEYS[1], "t")
else
  redis.call("HSET", KEYS[1], "t", string.format("%.17g", back))
end
return {1, 0, 0}
''';

/// The SHA-1 of [refundScript].
final String refundScriptSha = sha1
    .convert(utf8.encode(refundScript))
    .toString();
