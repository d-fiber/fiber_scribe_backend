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
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/clients/valkey/protocol/resp_reader.dart';
import 'package:scribe/src/clients/valkey/protocol/resp_writer.dart';
import 'package:scribe/src/clients/valkey/valkey_exception.dart';

/// One connection to Valkey, which pipelines its commands.
///
/// A command is written as soon as it is sent, without waiting for the
/// replies of those before it, and replies come back in order. A command
/// that waits past its timeout leaves the connection in an unknown state:
/// the connection is closed, every pending command fails, and the pool opens
/// a new one for the next command.
///
/// A connection opened with `onPush` also carries what Valkey sends unasked
/// once it subscribes: a `message` or `pmessage` array goes to `onPush`
/// instead of answering a command, whatever arrives around it.
final class ValkeyConnection {
  /// The connection on [_socket], listening to it at once; [open] builds
  /// one.
  ///
  /// A write to a socket Valkey has already closed, on a restart, a
  /// failover or a `CLIENT KILL`, reports its error on `done` of the
  /// socket; left unhandled there, it would end the process. It is ignored
  /// there, since the same break reaches the reading side, which fails
  /// every pending command with a [ValkeyUnavailable].
  ValkeyConnection._(this._socket, this._timeout, this._onPush) {
    _socket
      ..listen(
        _onData,
        onError: (Object error) => _fail('the connection broke: $error'),
        onDone: () => _fail('Valkey closed the connection'),
        cancelOnError: true,
      )
      ..done.ignore();
  }

  /// Opens a connection to the server [url] leads to, authenticates, and
  /// selects its database.
  ///
  /// A [ValkeyTopology.server] address leads to its host. A
  /// [ValkeyTopology.sentinel] address leads to the master its Sentinels
  /// name at this moment, asked again on every opening, so a connection
  /// opened after a failover reaches the new master; the server is asked
  /// for its `ROLE` before anything else, since a Sentinel may still name
  /// a master that was just demoted. A [ValkeyTopology.cluster] address
  /// leads to the first of its nodes that answers, which serves a
  /// subscription; the cluster client opens each node itself, on
  /// [ValkeyUrl.at].
  ///
  /// Throws a [ValkeyUnavailable] when no server can be reached in time,
  /// when no Sentinel names a master, or when the connection would send
  /// the password in clear text outside the network, and a
  /// [ValkeyCommandFailure] when Valkey refuses the credentials.
  ///
  /// ```dart
  /// final connection = await ValkeyConnection.open(
  ///   ValkeyUrl.parse('valkey+sentinel://s1,s2,s3?master=main'),
  /// );
  /// ```
  static Future<ValkeyConnection> open(
    ValkeyUrl url, {
    void Function(List<Object?> push)? onPush,
  }) => switch (url.topology) {
    ValkeyTopology.server => _connect(url, onPush),
    ValkeyTopology.sentinel => _openMaster(url, onPush),
    ValkeyTopology.cluster => _openAny(url, onPush),
  };

  /// Opens a connection to the host of [url], authenticates, and selects
  /// its database.
  static Future<ValkeyConnection> _connect(
    ValkeyUrl url,
    void Function(List<Object?> push)? onPush,
  ) async {
    if (url.exposesPassword) {
      throw const ValkeyUnavailable(
        'the Valkey password would go in clear text to a host outside the '
        'network: the address takes valkeys://',
      );
    }
    final Socket socket;
    try {
      socket = url.secure
          ? await SecureSocket.connect(
              url.host,
              url.port,
              timeout: url.connectTimeout,
              context: url.context,
            )
          : await Socket.connect(
              url.host,
              url.port,
              timeout: url.connectTimeout,
            );
    } on SocketException catch (error) {
      throw ValkeyUnavailable(
        'Valkey at ${url.host}:${url.port} did not answer: ${error.message}',
      );
    } on HandshakeException catch (error) {
      throw ValkeyUnavailable('TLS with Valkey failed: ${error.message}');
    }
    socket.setOption(SocketOption.tcpNoDelay, true);
    final connection = ValkeyConnection._(socket, url.timeout, onPush);
    try {
      if (url.password != null) {
        await connection.send([
          'AUTH',
          ?url.username,
          url.password!,
        ]);
      }
      if (url.database != 0) await connection.send(['SELECT', url.database]);
    } on Object {
      await connection.close();
      rethrow;
    }
    return connection;
  }

  /// Opens a connection to the master the Sentinels of [url] name, once
  /// the server confirms with `ROLE` that it is the master.
  static Future<ValkeyConnection> _openMaster(
    ValkeyUrl url,
    void Function(List<Object?> push)? onPush,
  ) async {
    final connection = await _connect(await _askSentinels(url), onPush);
    try {
      final role = await connection.send(['ROLE']);
      if (role is! List || role.isEmpty || role.first != 'master') {
        throw const ValkeyUnavailable(
          'the server the Sentinels name is not a master',
        );
      }
    } on Object {
      await connection.close();
      rethrow;
    }
    return connection;
  }

  /// The address of the master the Sentinels of [url] name, asking each
  /// Sentinel in the order of the address until one names it.
  ///
  /// A Sentinel that cannot be reached, refuses its credentials, does not
  /// know the master or names one [ValkeyUrl.trusts] refuses, which would
  /// receive the password, is passed over for the next one. Throws a
  /// [ValkeyUnavailable] when none names it, with the reason of the last.
  static Future<ValkeyUrl> _askSentinels(ValkeyUrl url) async {
    var reason = 'no Sentinel answered';
    for (final node in url.nodes) {
      try {
        final sentinel = await _connect(url.sentinelAt(node), null);
        try {
          final reply = await sentinel.send([
            'SENTINEL',
            'get-master-addr-by-name',
            url.master!,
          ]);
          if (reply case [final String host, final String port]) {
            final number = int.tryParse(port) ?? 0;
            final master = (host: host, port: number);
            if (host.isNotEmpty && number > 0 && number < 65536) {
              if (url.trusts(master)) return url.at(master);
              throw ValkeyUnavailable(
                'a Sentinel named the master $host:$number, outside the '
                'network of the address',
              );
            }
          }
          reason = 'a Sentinel does not know the master';
        } finally {
          await sentinel.close();
        }
      } on ValkeyException catch (error) {
        reason = error.message;
      }
    }
    throw ValkeyUnavailable(
      'no Sentinel named the master ${url.master}: $reason',
    );
  }

  /// Opens a connection to the first node of the cluster [url] that
  /// answers, in the order of the address.
  ///
  /// Throws what opening the last node threw when none answers, and a
  /// [ValkeyCommandFailure] at once when a node refuses the credentials,
  /// which the other nodes would refuse too.
  static Future<ValkeyConnection> _openAny(
    ValkeyUrl url,
    void Function(List<Object?> push)? onPush,
  ) async {
    ValkeyUnavailable? last;
    for (final node in url.nodes) {
      try {
        return await _connect(url.at(node), onPush);
      } on ValkeyUnavailable catch (error) {
        last = error;
      }
    }
    throw last!;
  }

  /// The socket, plain or TLS, the commands are written to.
  final Socket _socket;

  /// The longest a command waits for its reply, the `timeout_ms` of the
  /// address.
  final Duration _timeout;

  /// What receives the messages of a subscription, or null on a connection
  /// that only answers commands.
  final void Function(List<Object?> push)? _onPush;

  /// Completed once this connection is closed, by either side.
  final Completer<void> _closed = Completer();

  /// The reader that cuts the incoming bytes into replies.
  final RespReader _reader = RespReader();

  /// The commands encoded since the last write to the socket, which
  /// [_flush] writes together.
  final BytesBuilder _outgoing = BytesBuilder(copy: false);

  /// The commands sent and not yet answered, oldest first, which is the
  /// order their replies arrive in.
  final Queue<Completer<Object?>> _pending = Queue();

  /// Whether this connection can still carry commands.
  bool _open = true;

  /// Whether this connection can still carry commands.
  bool get isOpen => _open;

  /// Completes once this connection is closed, by either side.
  Future<void> get done => _closed.future;

  /// Sends [command] and answers its reply.
  ///
  /// Throws a [ValkeyCommandFailure] when Valkey answers an error, and a
  /// [ValkeyUnavailable] when the connection breaks or the reply takes longer
  /// than the timeout.
  Future<Object?> send(List<Object> command) {
    if (!_open) {
      return Future.error(const ValkeyUnavailable('the connection is closed'));
    }
    final completer = Completer<Object?>();
    _pending.add(completer);
    _write(RespWriter.encode(command));
    return completer.future.timeout(
      _timeout,
      onTimeout: () {
        _fail('Valkey did not answer within ${_timeout.inMilliseconds} ms');
        throw const ValkeyUnavailable('Valkey did not answer in time');
      },
    );
  }

  /// QueueCapability [bytes] for the socket, and schedules [_flush] when they are
  /// the first since the last one.
  ///
  /// Callers that send in the same turn of the event loop, such as the
  /// requests whose replies arrived in one chunk, share one write to the
  /// socket instead of making one each.
  void _write(Uint8List bytes) {
    if (_outgoing.isEmpty) scheduleMicrotask(_flush);
    _outgoing.add(bytes);
  }

  /// Writes every queued command to the socket at once.
  void _flush() {
    final bytes = _outgoing.takeBytes();
    if (_open) _socket.add(bytes);
  }

  /// Closes this connection; pending commands fail.
  Future<void> close() async {
    _fail('the connection was closed');
    _socket.destroy();
  }

  /// Hands each complete reply in [chunk] to the oldest pending command, or
  /// to `onPush` when it is a message.
  ///
  /// It runs as the socket's listener, where an exception would reach no
  /// command: a reply that cannot be read fails the connection, and with it
  /// every pending command, with the [ValkeyUnavailable] the reader threw.
  ///
  /// On a connection without `onPush`, Valkey only ever answers a command,
  /// so bytes left once no command waits fail the connection too: kept,
  /// they would pile up in the reader with no timeout to bound them, or
  /// answer the next command in place of its own reply.
  void _onData(List<int> chunk) {
    _reader.add(chunk);
    while (_pending.isNotEmpty || _onPush != null) {
      final Object? reply;
      try {
        reply = _reader.next();
      } on ValkeyUnavailable catch (error) {
        _fail(error.message);
        return;
      }
      if (identical(reply, RespReader.incomplete)) return;
      if (_onPush != null && _isPush(reply)) {
        _onPush(reply! as List<Object?>);
        continue;
      }
      if (_pending.isEmpty) continue;
      final completer = _pending.removeFirst();
      if (completer.isCompleted) continue;
      if (reply is ValkeyCommandFailure) {
        completer.completeError(reply);
      } else {
        completer.complete(reply);
      }
    }
    if (!_reader.isEmpty) _fail('Valkey sent a reply no command asked for');
  }

  /// Whether [reply] is a message of a subscription, a `message` or
  /// `pmessage` array, rather than the answer to a command.
  static bool _isPush(Object? reply) =>
      reply is List &&
      reply.isNotEmpty &&
      (reply.first == 'message' || reply.first == 'pmessage');

  /// Closes this connection for [reason] and fails every pending command
  /// with a [ValkeyUnavailable] that says it; a second call does nothing.
  void _fail(String reason) {
    if (!_open) return;
    _open = false;
    _closed.complete();
    final error = ValkeyUnavailable(reason);
    while (_pending.isNotEmpty) {
      final completer = _pending.removeFirst();
      if (!completer.isCompleted) completer.completeError(error);
    }
    _socket.destroy();
  }
}
