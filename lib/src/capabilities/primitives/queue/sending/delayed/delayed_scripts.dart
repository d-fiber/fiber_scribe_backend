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

/// The Lua scripts of `ValkeyDelayedJobs`, each run whole by Valkey.
///
/// Those that need the time read the clock of Valkey by `TIME`, so that
/// instances whose clocks drift agree on what is due. Each touches only
/// keys in the slot of `QueueKeys.delayed`, `<prefix>q:delayed`, so that it
/// also runs on a Valkey cluster.
library;

/// The script of `ValkeyDelayedJobs.park`: parks a member at its due time on
/// the clock of Valkey, and indexes it by the identifier of its job.
const String parkScript = '''
local time = redis.call("TIME")
local now = tonumber(time[1]) * 1000 + math.floor(tonumber(time[2]) / 1000)
redis.call("ZADD", KEYS[1], now + tonumber(ARGV[1]), ARGV[2])
redis.call("HSET", KEYS[2], ARGV[3], ARGV[2])
return 1
''';

/// The script of `ValkeyDelayedJobs.debounce`: removes the member the pointer
/// names, parks the new one, and points at it.
///
/// The pointer is `QueueKeys.debounce`, `{<prefix>q:delayed}:debounce:...`,
/// whose tag puts it in the slot of the sorted set, so the script also runs
/// on a Valkey cluster.
const String debounceScript = '''
local old = redis.call("GET", KEYS[2])
if old and redis.call("ZREM", KEYS[1], old) == 1 then
local id = cjson.decode(cjson.decode(old)["body"])["id"]
if redis.call("HGET", KEYS[3], id) == old then redis.call("HDEL", KEYS[3], id) end
end
local time = redis.call("TIME")
local now = tonumber(time[1]) * 1000 + math.floor(tonumber(time[2]) / 1000)
redis.call("ZADD", KEYS[1], now + tonumber(ARGV[1]), ARGV[2])
redis.call("SET", KEYS[2], ARGV[2], "PX", tonumber(ARGV[1]) + tonumber(ARGV[3]))
redis.call("HSET", KEYS[3], ARGV[4], ARGV[2])
return 1
''';

/// The script that removes published members, given as pairs of a member
/// and its identifier in `ARGV`, and each identifier while it still names
/// its member rather than a retry parked since.
///
/// One call removes a whole turn of `ValkeyDelayedJobs.promote`, instead of one
/// round trip per member.
const String doneScript = '''
for i = 1, #ARGV, 2 do
redis.call("ZREM", KEYS[1], ARGV[i])
if redis.call("HGET", KEYS[2], ARGV[i + 1]) == ARGV[i] then redis.call("HDEL", KEYS[2], ARGV[i + 1]) end
end
return 1
''';

/// The script of `ValkeyDelayedJobs.cancel`: removes the member the identifier names, and
/// answers whether it was still parked.
const String cancelScript = '''
local member = redis.call("HGET", KEYS[2], ARGV[1])
if not member then return 0 end
redis.call("HDEL", KEYS[2], ARGV[1])
return redis.call("ZREM", KEYS[1], member)
''';

/// The script of `ValkeyDelayedJobs.promote`: leases the due members, pushing
/// their time by the lease, and answers them.
const String claimScript = '''
local time = redis.call("TIME")
local now = tonumber(time[1]) * 1000 + math.floor(tonumber(time[2]) / 1000)
local due = redis.call("ZRANGEBYSCORE", KEYS[1], "-inf", now, "LIMIT", 0, tonumber(ARGV[1]))
for _, member in ipairs(due) do
redis.call("ZADD", KEYS[1], now + tonumber(ARGV[2]), member)
end
return due
''';
