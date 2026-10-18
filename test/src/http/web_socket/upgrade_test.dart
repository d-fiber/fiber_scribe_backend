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

import 'package:scribe/scribe.dart';
import 'package:test/test.dart';

import '../../support/engine_mode.dart';

Future<HttpServer> _serve(Handler handler) {
  return serve(handler, InternetAddress.loopbackIPv4, 0);
}

Future<String> _statusOf(HttpServer server, String request) async {
  final raw = await Socket.connect('127.0.0.1', server.port);
  addTearDown(raw.destroy);
  raw.write(request);
  final reply = await raw.cast<List<int>>().transform(latin1.decoder).first;
  return reply.split('\r\n').first;
}

Future<void> _flood(Socket raw, int declared, Completer<void> closed) async {
  final chunk = List<int>.filled(64 * 1024, 0x61);
  var sent = 0;
  try {
    while (!closed.isCompleted && sent < declared) {
      raw.add(chunk);
      await raw.flush();
      sent += chunk.length;
    }
  } on SocketException {
    return;
  }
}

Handler _echo({int maxMessageBytes = 64 * 1024}) => webSocketHandler(
  (channel, protocol) => channel.stream.listen(channel.sink.add),
  maxMessageBytes: maxMessageBytes,
);

void main() {
  group(
    'webSocketHandler',
    () {
      test('echoes what the client sends, with the agreed protocol', () async {
        final server = await _serve(
          webSocketHandler(
            (channel, protocol) {
              channel.stream.listen(
                (message) => channel.sink.add('$protocol:$message'),
              );
            },
            protocols: ['chat'],
          ),
        );
        addTearDown(() => server.close(force: true));

        final socket = await WebSocket.connect(
          'ws://127.0.0.1:${server.port}',
          protocols: ['chat'],
        );
        socket.add('hello');

        expect(await socket.first, 'chat:hello');
        expect(socket.protocol, 'chat');
        await socket.close();
      });

      test('agrees on scribe beside a token, without sending the token back, '
          'when it is given no protocols', () async {
        final server = await _serve(_echo());
        addTearDown(() => server.close(force: true));

        final socket = await WebSocket.connect(
          'ws://127.0.0.1:${server.port}',
          protocols: ['scribe', 'bearer.secret-token'],
        );

        expect(socket.protocol, 'scribe');
        await socket.close();
      });

      test(
        'refuses an origin it does not allow, and accepts one it does',
        () async {
          final server = await _serve(
            webSocketHandler(
              (channel, protocol) {},
              allowedOrigins: ['https://ok.test'],
            ),
          );
          addTearDown(() => server.close(force: true));
          final url = 'ws://127.0.0.1:${server.port}';

          await expectLater(
            WebSocket.connect(url, headers: {'Origin': 'https://evil.test'}),
            throwsA(isA<WebSocketException>()),
          );
          final accepted = await WebSocket.connect(
            url,
            headers: {'Origin': 'https://OK.test'},
          );
          await accepted.close();
        },
      );

      test(
        'lets in the pages of its own origin alone, and clients without one, '
        'by default',
        () async {
          final server = await _serve(_echo());
          addTearDown(() => server.close(force: true));
          final url = 'ws://127.0.0.1:${server.port}';

          await expectLater(
            WebSocket.connect(url, headers: {'Origin': 'https://evil.test'}),
            throwsA(isA<WebSocketException>()),
          );
          final same = await WebSocket.connect(
            url,
            headers: {'Origin': 'http://127.0.0.1:${server.port}'},
          );
          await same.close();
          final outside = await WebSocket.connect(url);
          await outside.close();
        },
      );

      test('lets every origin in when its origins hold *', () async {
        final server = await _serve(
          webSocketHandler((channel, protocol) {}, allowedOrigins: ['*']),
        );
        addTearDown(() => server.close(force: true));

        final socket = await WebSocket.connect(
          'ws://127.0.0.1:${server.port}',
          headers: {'Origin': 'https://elsewhere.test'},
        );
        await socket.close();
      });

      test('closes with 1009 a message past 64 KiB by default', () async {
        final server = await _serve(
          webSocketHandler(
            (channel, protocol) => channel.stream.listen(channel.sink.add),
          ),
        );
        addTearDown(() => server.close(force: true));
        final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}');
        final replies = StreamIterator(socket);

        socket.add('x' * (64 * 1024));
        expect(await replies.moveNext(), isTrue);
        expect((replies.current as String).length, 64 * 1024);
        socket.add('x' * (64 * 1024 + 1));
        while (await replies.moveNext()) {}

        expect(socket.closeCode, 1009);
      });

      test('answers 404 to a request that is not an upgrade', () async {
        final server = await _serve(webSocketHandler((channel, protocol) {}));
        addTearDown(() => server.close(force: true));
        final client = HttpClient();
        addTearDown(() => client.close(force: true));

        final response = await (await client.get(
          '127.0.0.1',
          server.port,
          '/',
        )).close();

        expect(response.statusCode, 404);
      });

      test('closes a connection that stops answering pings', () async {
        final closed = Completer<void>();
        final server = await _serve(
          webSocketHandler(
            (channel, protocol) =>
                channel.stream.listen(null, onDone: closed.complete),
            pingInterval: const Duration(milliseconds: 50),
          ),
        );
        addTearDown(() => server.close(force: true));
        final raw = await Socket.connect('127.0.0.1', server.port);
        addTearDown(raw.destroy);
        raw.write(
          'GET / HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n'
          'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n',
        );

        await closed.future.timeout(const Duration(seconds: 5));
      });

      test('refuses an upgrade that misses or mistakes a header', () async {
        final server = await _serve(_echo());
        addTearDown(() => server.close(force: true));
        const upgrade =
            'Host: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n';
        const key = 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n';

        expect(
          await _statusOf(
            server,
            'POST / HTTP/1.1\r\n$upgrade${key}Sec-WebSocket-Version: 13\r\n'
            'Content-Length: 0\r\n\r\n',
          ),
          contains('404'),
        );
        expect(
          await _statusOf(server, 'GET / HTTP/1.1\r\n$upgrade$key\r\n'),
          contains('400'),
        );
        expect(
          await _statusOf(
            server,
            'GET / HTTP/1.1\r\n$upgrade${key}Sec-WebSocket-Version: 12\r\n\r\n',
          ),
          contains('404'),
        );
        expect(
          await _statusOf(
            server,
            'GET / HTTP/1.1\r\n${upgrade}Sec-WebSocket-Version: 13\r\n\r\n',
          ),
          contains('400'),
        );
      });

      test('closes with 1009 a message past maxMessageBytes', () async {
        final server = await _serve(_echo(maxMessageBytes: 1024));
        addTearDown(() => server.close(force: true));
        final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}');

        socket.add('small');
        final replies = StreamIterator(socket);
        expect(await replies.moveNext(), isTrue);
        expect(replies.current, 'small');
        socket.add('x' * 2000);
        while (await replies.moveNext()) {}

        expect(socket.closeCode, 1009);
      });

      test('cuts off a huge frame before the server holds it', () async {
        final server = await _serve(_echo());
        addTearDown(() => server.close(force: true));
        final raw = await Socket.connect('127.0.0.1', server.port);
        addTearDown(raw.destroy);
        final received = <int>[];
        final closed = Completer<void>();
        raw
          ..listen(received.addAll, onDone: closed.complete, onError: (_) {})
          ..write(
            'GET / HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n'
            'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n',
          );
        const declared = 100 << 20;
        final before = ProcessInfo.currentRss;
        raw.add(<int>[
          0x81,
          0xff,
          for (var shift = 56; shift >= 0; shift -= 8)
            (declared >> shift) & 0xff,
          0,
          0,
          0,
          0,
        ]);
        await _flood(raw, declared, closed);
        await closed.future.timeout(const Duration(seconds: 5));

        expect(ProcessInfo.currentRss - before, lessThan(64 << 20));
        expect(
          latin1.decode(received).contains('message too big'),
          isTrue,
        );
      });
    },
    skip: socketsOnShelfOnly,
  );
}
