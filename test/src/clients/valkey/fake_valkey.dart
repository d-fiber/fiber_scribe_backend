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
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// What a [FakeValkey] answers to a command: the reply to encode, or
/// [FakeValkey.hangUp] to close the connection instead.
typedef FakeAnswer = Object? Function(List<Object?> command);

/// A server on a loopback port that speaks RESP2 as Valkey does and
/// answers each command with what the test decides.
///
/// The tests of the client need servers that Valkey cannot play: a
/// Sentinel, a node of a cluster that redirects, a master that turned
/// into a replica. Each test describes the replies it needs, and reads
/// back the commands the client sent.
///
/// A reply is encoded from its Dart value: a [String] as a bulk string,
/// an [int] as an integer, a [List] as an array, null as a null bulk
/// string, and a [FakeError] as an error.
///
/// ```dart
/// final sentinel = await FakeValkey.start((command) => switch (command) {
///   ['SENTINEL', 'get-master-addr-by-name', 'main'] => ['127.0.0.1', '6379'],
///   _ => const FakeError('ERR unknown command'),
/// });
/// addTearDown(sentinel.close);
/// ```
final class FakeValkey {
  /// A fake listening on [_server], answering with [_answer].
  FakeValkey._(this._server, this._answer) {
    _server.listen(_accept);
  }

  /// Starts a fake on a free loopback port that answers each command with
  /// what [answer] returns for it.
  static Future<FakeValkey> start(FakeAnswer answer) async => FakeValkey._(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    answer,
  );

  /// The answer that closes the connection instead of replying.
  static const Object hangUp = _HangUp();

  /// The listening socket.
  final ServerSocket _server;

  /// What decides each reply.
  final FakeAnswer _answer;

  /// The connections accepted and not yet closed.
  final Set<Socket> _clients = {};

  /// Every command received, in the order received, on any connection.
  final List<List<Object?>> commands = [];

  /// How many connections this fake accepted.
  int accepted = 0;

  /// The port this fake listens on.
  int get port => _server.port;

  /// Closes every open connection, as a server that restarts or a
  /// Sentinel that demotes a master does, and keeps listening.
  void dropConnections() {
    for (final client in _clients.toList()) {
      client.destroy();
    }
    _clients.clear();
  }

  /// Stops listening and closes every connection.
  Future<void> close() async {
    dropConnections();
    await _server.close();
  }

  /// Reads the commands of [client] and writes the reply of each.
  void _accept(Socket client) {
    accepted++;
    _clients.add(client);
    client.done.ignore();
    final reader = _CommandReader();
    client.listen(
      (chunk) {
        reader.add(chunk);
        for (
          var arguments = reader.next();
          arguments != null;
          arguments = reader.next()
        ) {
          commands.add(arguments);
          final reply = _answer(arguments);
          if (identical(reply, hangUp)) {
            _clients.remove(client);
            client.destroy();
            return;
          }
          client.add(utf8.encode(_encode(reply)));
        }
      },
      onError: (Object _) => _clients.remove(client),
      onDone: () => _clients.remove(client),
    );
  }

  /// The RESP2 encoding of [reply].
  static String _encode(Object? reply) => switch (reply) {
    null => '\$-1\r\n',
    final FakeError error => '-${error.message}\r\n',
    final int number => ':$number\r\n',
    final String text => '\$${utf8.encode(text).length}\r\n$text\r\n',
    final List<Object?> items =>
      '*${items.length}\r\n${items.map(_encode).join()}',
    _ => throw ArgumentError.value(reply, 'reply', 'not a RESP2 value'),
  };
}

/// An error reply of a [FakeValkey], written `-message`.
final class FakeError {
  /// The error whose line is [message], such as `MOVED 3999 127.0.0.1:7001`.
  const FakeError(this.message);

  /// The line of the error, its code first.
  final String message;
}

/// The marker of [FakeValkey.hangUp].
final class _HangUp {
  /// The single instance.
  const _HangUp();
}

/// A reader of the commands a client sends, arrays of bulk strings, cut
/// from the chunks of a socket.
///
/// The fake only reads what the client of scribe writes, so a command that
/// is not such an array is a bug of the test, which it reports by throwing.
final class _CommandReader {
  /// The bytes received and not yet read as a command.
  final BytesBuilder _pending = BytesBuilder();

  /// Keeps [chunk] for the next commands.
  void add(List<int> chunk) => _pending.add(chunk);

  /// The next whole command, its arguments decoded from UTF-8, or null when
  /// its bytes have not all arrived.
  List<Object?>? next() {
    final bytes = _pending.toBytes();
    var at = 0;
    int? number(int kind) {
      if (at >= bytes.length) return null;
      if (bytes[at] != kind) throw StateError('not a RESP2 command');
      final end = bytes.indexOf(0x0d, at);
      if (end < 0 || end + 1 >= bytes.length) return null;
      final value = int.parse(ascii.decode(bytes.sublist(at + 1, end)));
      at = end + 2;
      return value;
    }

    final count = number(0x2a);
    if (count == null) return null;
    final arguments = <Object?>[];
    for (var index = 0; index < count; index++) {
      final length = number(0x24);
      if (length == null || at + length + 2 > bytes.length) return null;
      arguments.add(utf8.decode(bytes.sublist(at, at + length)));
      at += length + 2;
    }
    _pending
      ..clear()
      ..add(Uint8List.sublistView(bytes, at));
    return arguments;
  }
}
