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
import 'dart:io';
import 'dart:typed_data';

import 'package:scribe/src/http/web_socket/capped_socket.dart';
import 'package:test/test.dart';

final class _CountingSocket implements Socket {
  _CountingSocket(this._inner);

  final Socket _inner;

  int read = 0;

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return _inner
        .map((chunk) {
          read += chunk.length;
          return chunk;
        })
        .listen(
          onData,
          onError: onError,
          onDone: onDone,
          cancelOnError: cancelOnError,
        );
  }

  @override
  void destroy() => _inner.destroy();

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<int> _maskedTextHeader(int length) => <int>[
  0x81,
  0xff,
  for (var shift = 56; shift >= 0; shift -= 8) (length >> shift) & 0xff,
  0,
  0,
  0,
  0,
];

Future<void> _send(Socket client, int bytes) async {
  final chunk = Uint8List(64 * 1024);
  for (var sent = 0; sent < bytes; sent += chunk.length) {
    client.add(chunk);
    await client.flush();
    await Future<void>.delayed(Duration.zero);
  }
}

Future<(Socket client, Socket server)> _connectedPair() async {
  final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(listener.close);
  final accepted = listener.first;
  final client = await Socket.connect(
    InternetAddress.loopbackIPv4,
    listener.port,
  );
  addTearDown(client.destroy);
  final server = await accepted;
  addTearDown(server.destroy);
  return (client, server);
}

void main() {
  group('CappedSocket', () {
    test('stops reading the socket once a message passes its bound', () async {
      final (client, server) = await _connectedPair();
      final counted = _CountingSocket(server);
      final refused = Completer<void>();
      var handedOver = 0;
      CappedSocket(
        counted,
        64 * 1024,
        onTooLarge: refused.complete,
      ).listen((chunk) => handedOver += chunk.length);

      client.add(_maskedTextHeader(100 << 20));
      final flooding = _send(client, 16 << 20);
      await refused.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final readOnceHeldBack = counted.read;
      await Future<void>.delayed(const Duration(milliseconds: 500));

      expect(handedOver, 0, reason: 'no byte of the message reaches dart:io');
      expect(
        counted.read,
        lessThan(1 << 20),
        reason: 'the server reads one chunk of the message at most',
      );
      expect(
        counted.read,
        readOnceHeldBack,
        reason: 'the server reads nothing more while the client floods',
      );
      client.destroy();
      await flooding;
    });

    test('hands over a message within its bound as it came', () async {
      final (client, server) = await _connectedPair();
      final frame = [0x81, 0x82, 0, 0, 0, 0, 0x68, 0x69];
      final received = <int>[];
      final whole = Completer<void>();
      CappedSocket(
        server,
        2,
        onTooLarge: () => fail('a message of two bytes was refused'),
      ).listen((chunk) {
        received.addAll(chunk);
        if (received.length == frame.length) whole.complete();
      });

      client.add(frame);
      await whole.future.timeout(const Duration(seconds: 5));

      expect(received, frame);
    });
  });
}
