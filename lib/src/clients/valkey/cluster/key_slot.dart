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
import 'dart:typed_data';

import 'package:scribe/src/clients/valkey/valkey_exception.dart';

/// The number of hash slots a cluster divides its keys among, 16384.
const int slotCount = 16384;

/// The hash slot of [key] in a Valkey cluster, 0 to 16383.
///
/// A cluster gives each slot to one node, and a key lives on the node of
/// its slot: the CRC16 of the key, in its XMODEM form, modulo 16384. When
/// the key holds a hash tag, a `{` followed later by a `}` with at least
/// one byte between, only the bytes between the first `{` and the next
/// `}` are hashed, so keys that share a tag share a slot, the one way to
/// keep the keys of a multi-key command or a script together.
///
/// [key] is a [String], hashed as its UTF-8 bytes, an [int], hashed as its
/// decimal digits, or bytes, as `RespWriter` writes each.
///
/// ```dart
/// keySlot('123456789'); // 12739
/// keySlot('{user:42}:sessions') == keySlot('{user:42}:profile'); // true
/// ```
int keySlot(Object key) {
  final bytes = switch (key) {
    final String text => utf8.encode(text),
    final int number => ascii.encode('$number'),
    final List<int> raw => raw,
    _ => throw ArgumentError.value(key, 'key', 'must be String, int or bytes'),
  };
  var start = 0;
  var end = bytes.length;
  final open = bytes.indexOf(0x7b);
  if (open >= 0) {
    final close = bytes.indexOf(0x7d, open + 1);
    if (close > open + 1) {
      start = open + 1;
      end = close;
    }
  }
  var crc = 0;
  for (var index = start; index < end; index++) {
    crc = ((crc << 8) & 0xffff) ^ _crcTable[((crc >> 8) ^ bytes[index]) & 0xff];
  }
  return crc & (slotCount - 1);
}

/// The slot every key of [command] belongs to, or null for a command that
/// touches no key, which any node answers.
///
/// The keys are found by the name of the command, as `COMMAND INFO`
/// describes them: the first argument for most commands, every argument
/// for `DEL` or `MGET`, the counted keys of `EVAL` and `FCALL`, the streams
/// of `XREAD`. A command this table does not know is routed by its first
/// argument; if that is wrong, the node it reaches redirects it.
///
/// Throws a [ValkeyCommandFailure] with the `CROSSSLOT` code Valkey itself
/// answers when the keys of one command fall in several slots, before
/// anything is sent: a cluster runs a command on one node, and only keys
/// that share a hash tag are sure to share it. Throws one too for a
/// command that acts on a single node, such as `SCAN`, `KEYS`, `FLUSHDB`,
/// `SCRIPT` or `MULTI`, which on a cluster would quietly see or change one
/// node out of several.
///
/// ```dart
/// commandSlot(['GET', '123456789']); // 12739
/// commandSlot(['PING']); // null
/// commandSlot(['MGET', 'a', 'b']); // throws: a and b hash apart
/// ```
int? commandSlot(List<Object> command) {
  int? slot;
  for (final key in _keysOf(command)) {
    final next = keySlot(key);
    if (slot != null && slot != next) {
      throw ValkeyCommandFailure(
        "CROSSSLOT Keys in request don't hash to the same slot: the keys of "
        '${_nameOf(command)} must share a hash tag on a cluster',
      );
    }
    slot = next;
  }
  return slot;
}

/// The lookup table of the CRC16 XMODEM checksum, polynomial 0x1021, one
/// entry per byte value.
final Uint16List _crcTable = Uint16List.fromList([
  for (var byte = 0; byte < 256; byte++) _crcOfByte(byte),
]);

/// The CRC16 XMODEM checksum of the single byte [byte], an entry of
/// [_crcTable].
int _crcOfByte(int byte) {
  var crc = byte << 8;
  for (var bit = 0; bit < 8; bit++) {
    crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1;
  }
  return crc & 0xffff;
}

/// The name of [command], in capitals, or an empty text when it has none.
String _nameOf(List<Object> command) => switch (command.firstOrNull) {
  final String name => name.toUpperCase(),
  _ => '',
};

/// The commands that touch no key, which any node of a cluster answers.
const Set<String> _keyless = {
  'ACL',
  'ASKING',
  'AUTH',
  'BGREWRITEAOF',
  'BGSAVE',
  'CLIENT',
  'CLUSTER',
  'COMMAND',
  'CONFIG',
  'DEBUG',
  'ECHO',
  'HELLO',
  'INFO',
  'LASTSAVE',
  'LATENCY',
  'LOLWUT',
  'MODULE',
  'MONITOR',
  'PING',
  'PSUBSCRIBE',
  'PUBLISH',
  'PUBSUB',
  'PUNSUBSCRIBE',
  'QUIT',
  'READONLY',
  'READWRITE',
  'RESET',
  'ROLE',
  'SAVE',
  'SHUTDOWN',
  'SLOWLOG',
  'SUBSCRIBE',
  'TIME',
  'UNSUBSCRIBE',
  'WAIT',
  'WAITAOF',
};

/// The commands that act on the one node they reach, refused on a
/// cluster: a scan or a flush would cover a share of the keys, a script
/// loaded or a transaction opened would live on one node.
const Set<String> _singleNode = {
  'DBSIZE',
  'DISCARD',
  'EXEC',
  'FLUSHALL',
  'FLUSHDB',
  'FUNCTION',
  'KEYS',
  'MULTI',
  'RANDOMKEY',
  'SCAN',
  'SCRIPT',
  'UNWATCH',
  'WATCH',
};

/// The commands whose every argument is a key.
const Set<String> _allKeys = {
  'DEL',
  'EXISTS',
  'MGET',
  'PFCOUNT',
  'PFMERGE',
  'SDIFF',
  'SDIFFSTORE',
  'SINTER',
  'SINTERSTORE',
  'SUNION',
  'SUNIONSTORE',
  'TOUCH',
  'UNLINK',
};

/// The commands whose first two arguments are keys.
const Set<String> _twoKeys = {
  'BLMOVE',
  'BRPOPLPUSH',
  'COPY',
  'GEOSEARCHSTORE',
  'LMOVE',
  'RENAME',
  'RENAMENX',
  'RPOPLPUSH',
  'SMOVE',
  'ZRANGESTORE',
};

/// The commands whose arguments are keys but the last, a timeout.
const Set<String> _keysThenTimeout = {
  'BLPOP',
  'BRPOP',
  'BZPOPMAX',
  'BZPOPMIN',
};

/// The commands whose subcommand comes first and whose key second.
const Set<String> _subcommandThenKey = {'MEMORY', 'OBJECT', 'XGROUP', 'XINFO'};

/// The keys of [command], by its name.
///
/// Throws a [ValkeyCommandFailure] for a command of [_singleNode].
List<Object> _keysOf(List<Object> command) {
  final name = _nameOf(command);
  if (_singleNode.contains(name)) {
    throw ValkeyCommandFailure(
      'ERR $name acts on one node of a cluster, which holds a share of the '
      'keys: it is refused on a +cluster address',
    );
  }
  final arguments = command.skip(1).toList();
  if (_keyless.contains(name) || arguments.isEmpty) return const [];
  if (_allKeys.contains(name)) return arguments;
  if (_twoKeys.contains(name)) return arguments.take(2).toList();
  if (_keysThenTimeout.contains(name)) {
    return arguments.take(arguments.length - 1).toList();
  }
  if (_subcommandThenKey.contains(name)) {
    return arguments.skip(1).take(1).toList();
  }
  return switch (name) {
    'MSET' || 'MSETNX' => [
      for (var index = 0; index < arguments.length; index += 2)
        arguments[index],
    ],
    'BITOP' => arguments.skip(1).toList(),
    'EVAL' ||
    'EVALSHA' ||
    'EVAL_RO' ||
    'EVALSHA_RO' ||
    'FCALL' ||
    'FCALL_RO' => _counted(arguments, 1),
    'ZUNION' ||
    'ZINTER' ||
    'ZDIFF' ||
    'ZINTERCARD' ||
    'SINTERCARD' ||
    'LMPOP' ||
    'ZMPOP' => _counted(arguments, 0),
    'BLMPOP' || 'BZMPOP' => _counted(arguments, 1),
    'ZUNIONSTORE' || 'ZINTERSTORE' || 'ZDIFFSTORE' => [
      arguments.first,
      ..._counted(arguments, 1),
    ],
    'XREAD' || 'XREADGROUP' => _streams(arguments),
    _ => [arguments.first],
  };
}

/// The keys counted by the argument at [count] of [arguments], which
/// follow it, as in `EVAL script 2 key1 key2 arg`.
List<Object> _counted(List<Object> arguments, int count) {
  if (count >= arguments.length) return const [];
  final number = int.tryParse('${arguments[count]}') ?? 0;
  return arguments.skip(count + 1).take(number).toList();
}

/// The streams of an `XREAD` or `XREADGROUP` of [arguments]: the first
/// half of what follows `STREAMS`, the second half being their ids.
List<Object> _streams(List<Object> arguments) {
  final at = arguments.indexWhere(
    (argument) => argument is String && argument.toUpperCase() == 'STREAMS',
  );
  if (at < 0) return const [];
  final rest = arguments.skip(at + 1).toList();
  return rest.take(rest.length ~/ 2).toList();
}
