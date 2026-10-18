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

import 'package:scribe/src/clients/valkey/connection/valkey_client.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_connection.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';

/// A small pool of pipelined connections to one Valkey server: the
/// [ValkeyClient] of a `valkey://` or `+sentinel` address, and of each node
/// of a cluster.
///
/// One connection pipelines every command, so a few are enough for a whole
/// process, and a pool of them keeps one slow reply from holding every
/// caller. The size comes from the `pool` parameter of the address.
///
/// Commands are spread over the connections in turn. A connection opens on
/// its first command, and a broken one is replaced on the next command that
/// lands on it, so a restart of Valkey costs the commands in flight and
/// nothing after. A command sent in the instant between Valkey closing an
/// idle connection and this process reading the close fails too, with a
/// [ValkeyUnavailable]: whether Valkey ran it before closing cannot be
/// told, so it is never sent again, since a second `INCR` or `XADD` would
/// count twice.
///
/// Behind a `+sentinel` address, each connection opens on the master the
/// Sentinels name at that moment. A failover reaches the pool in two ways:
/// Sentinel closes the connections of the demoted master, and a connection
/// that still reaches it gets `READONLY` on its first write and is closed;
/// either way, the connection that replaces it asks the Sentinels again.
///
/// ```dart
/// final pool = ValkeyPool(ValkeyUrl.parse('valkey://valkey:6379?pool=2'));
/// await pool.command(['SET', 'greeting', 'hello']);
/// await pool.close();
/// ```
final class ValkeyPool implements ValkeyClient {
  /// A pool of connections to the server of [url].
  ValkeyPool(this.url)
    : _slots = List<Future<ValkeyConnection>?>.filled(url.pool, null);

  @override
  final ValkeyUrl url;

  /// The connection of each slot, opening or open, or null before its first
  /// command and once it broke.
  final List<Future<ValkeyConnection>?> _slots;

  /// The slot the next command goes to.
  int _next = 0;

  /// Whether [close] ran, after which every command throws.
  bool _closed = false;

  /// Sends [command] and answers its reply.
  ///
  /// A `READONLY` error closes the connection it came on, then fails the
  /// command as any error does: the server became a replica, after a
  /// failover that Sentinel or a managed service ran, and the connection
  /// that replaces it reaches the new master.
  @override
  Future<Object?> command(List<Object> command) async {
    final connection = await _connection();
    return _leavingReplica(connection, connection.send(command));
  }

  /// Sends every one of [commands] on one connection, as [ValkeyClient]
  /// says; a `READONLY` error closes the connection, as in [command].
  @override
  Future<List<Object?>> pipeline(List<List<Object>> commands) async {
    if (commands.isEmpty) return const [];
    return Future.wait(await send(commands));
  }

  /// Sends every one of [commands] on one connection, without waiting
  /// between them, and answers the reply of each on its own.
  ///
  /// The cluster client sends through it, since each command of its
  /// pipeline may be redirected on its own; [pipeline] waits for all of
  /// them. Each reply must be listened to, as `Future.wait` does, or the
  /// error of one is reported as unhandled.
  Future<List<Future<Object?>>> send(List<List<Object>> commands) async {
    final connection = await _connection();
    return [
      for (final command in commands)
        _leavingReplica(connection, connection.send(command)),
    ];
  }

  @override
  Future<void> close() async {
    _closed = true;
    for (final (index, slot) in _slots.indexed) {
      _slots[index] = null;
      if (slot != null) {
        try {
          await (await slot).close();
        } on Object {
          continue;
        }
      }
    }
  }

  /// What [reply] answers, closing [connection] first when it fails with
  /// a `READONLY` error, the sign that the server it reaches became a
  /// replica.
  static Future<T> _leavingReplica<T>(
    ValkeyConnection connection,
    Future<T> reply,
  ) async {
    try {
      return await reply;
    } on ValkeyCommandFailure catch (error) {
      if (error.message.startsWith('READONLY')) await connection.close();
      rethrow;
    }
  }

  /// The open connection of the next slot, opened or replaced as needed.
  ///
  /// A slot whose connection closed is emptied and the next one tried, up to
  /// once per slot. Throws a [StateError] once the pool is closed, or when
  /// no connection stays open, and what [ValkeyConnection.open] throws when
  /// a connection cannot open.
  Future<ValkeyConnection> _connection({int attempt = 0}) async {
    if (_closed) throw StateError('The Valkey client is closed.');
    final index = _next;
    _next = (_next + 1) % _slots.length;
    final slot = _slots[index] ??= ValkeyConnection.open(url);
    try {
      final connection = await slot;
      if (connection.isOpen) return connection;
    } on Object {
      if (identical(_slots[index], slot)) _slots[index] = null;
      rethrow;
    }
    if (identical(_slots[index], slot)) _slots[index] = null;
    if (attempt >= _slots.length) {
      throw StateError('No Valkey connection stayed open.');
    }
    return _connection(attempt: attempt + 1);
  }
}
