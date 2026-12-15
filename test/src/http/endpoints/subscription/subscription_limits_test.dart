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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/shared/realtime/realtime_bus.dart';
import 'package:test/test.dart';

final class _Echo extends Subscription {
  @override
  Object? receive(ReceiveContext<Object?> context) => context.message;
}

final class _Listed extends Subscription {
  @override
  List<String> get allowedOrigins => ['https://app.test'];

  @override
  Object? receive(ReceiveContext<Object?> context) => context.message;
}

final class _Anywhere extends Subscription {
  @override
  List<String> get allowedOrigins => ['*'];

  @override
  Object? receive(ReceiveContext<Object?> context) => context.message;
}

final class _Hasty extends Subscription {
  @override
  int get maxMessagesPerSecond => 5;

  @override
  Object? receive(ReceiveContext<Object?> context) => context.message;
}

final class _Few extends Subscription {
  @override
  int get maxSocketsPerCaller => 2;

  @override
  Object? receive(ReceiveContext<Object?> context) => context.message;
}

final class _Brief extends Subscription {
  @override
  Duration get maxSocketAge => const Duration(milliseconds: 300);

  @override
  Object? receive(ReceiveContext<Object?> context) => context.message;
}

final class _Followed extends Subscription {
  @override
  int get maxBufferedBytes => 256 * 1024;

  @override
  List<Topic> send(SendContext context) => [Topic('feed')];
}

Future<HttpServer> _serve() {
  final router = RouteTable([
    ScribeRoute('/echo', Endpoints([_Echo()])),
    ScribeRoute('/listed', Endpoints([_Listed()])),
    ScribeRoute('/anywhere', Endpoints([_Anywhere()])),
    ScribeRoute('/hasty', Endpoints([_Hasty()])),
    ScribeRoute('/few', Endpoints([_Few()])),
    ScribeRoute('/brief', Endpoints([_Brief()])),
    ScribeRoute('/followed', Endpoints([_Followed()])),
  ]);
  return serve(
    const Pipeline()
        .addMiddleware(requestScope())
        .addMiddleware(
          (handler) => (context) {
            final account = context.request.headers['x-account'];
            if (account != null) {
              RequestScope.current!.identify(
                AuthenticatedCaller(id: account, role: 'member'),
              );
            }
            return handler(context);
          },
        )
        .addHandler(router.call),
    InternetAddress.loopbackIPv4,
    0,
  );
}

Future<String> _handshake(
  HttpServer server,
  String path,
  Map<String, String> headers,
) async {
  final socket = await Socket.connect('127.0.0.1', server.port);
  addTearDown(socket.destroy);
  final lines = [
    'GET $path HTTP/1.1',
    if (!headers.containsKey('host')) 'host: 127.0.0.1:${server.port}',
    'upgrade: websocket',
    'connection: Upgrade',
    'sec-websocket-key: dGhlIHNhbXBsZSBub25jZQ==',
    'sec-websocket-version: 13',
    for (final MapEntry(:key, :value) in headers.entries) '$key: $value',
  ];
  socket.write('${lines.join('\r\n')}\r\n\r\n');
  final reply = await socket.cast<List<int>>().transform(latin1.decoder).first;
  return reply.split('\r\n').first;
}

Future<WebSocket> _open(
  HttpServer server,
  String path, {
  Map<String, String> headers = const {},
}) async {
  final socket = await WebSocket.connect(
    'ws://127.0.0.1:${server.port}$path',
    headers: headers,
  );
  addTearDown(socket.close);
  return socket;
}

Future<int?> _closeOfOpening(
  HttpServer server,
  String path, [
  Map<String, String> headers = const {},
]) async {
  final socket = await WebSocket.connect(
    'ws://127.0.0.1:${server.port}$path',
    headers: headers,
  );
  addTearDown(socket.close);
  final first = await socket
      .cast<Object?>()
      .firstWhere((_) => true, orElse: () => null)
      .timeout(const Duration(seconds: 5));
  return first == null ? socket.closeCode : null;
}

const _switching = 'HTTP/1.1 101 Switching Protocols';

const _forbidden = 'HTTP/1.1 403 Forbidden';

void main() {
  late RealtimeBus hub;
  late HttpServer server;

  setUp(() async {
    hub = RealtimeBus.memory();
    RealtimeBus.current = hub;
    server = await _serve();
    addTearDown(() async {
      await server.close(force: true);
      await hub.close();
    });
  });

  group(
    'Subscription.allowedOrigins',
    () {
      test(
        'lets a page of the same origin in, and no other by default',
        () async {
          final self = 'http://127.0.0.1:${server.port}';

          expect(
            await _handshake(server, '/echo', {'origin': self}),
            _switching,
          );
          expect(
            await _handshake(server, '/echo', {'origin': 'https://evil.test'}),
            _forbidden,
          );
          expect(
            await _handshake(server, '/echo', {'origin': 'null'}),
            _forbidden,
          );
          expect(await _handshake(server, '/echo', const {}), _switching);
        },
      );

      test('compares the scheme and the port a browser sends', () async {
        Future<String> from(String origin, String host, [String? proto]) => _handshake(server, '/echo', {
          'origin': origin,
          'host': host,
          'x-forwarded-proto': ?proto,
        });

        expect(await from('http://app.test', 'app.test'), _switching);
        expect(await from('http://app.test', 'app.test:80'), _switching);
        expect(
          await from('https://app.test', 'app.test', 'https'),
          _forbidden,
          reason: 'the engine reads X-Forwarded-Proto behind trusted proxies',
        );
        expect(
          await from('https://app.test', 'app.test:443', 'https'),
          _forbidden,
        );
        expect(await from('http://app.test:8080', 'app.test:8080'), _switching);
        expect(await from('HTTP://App.Test', 'app.TEST'), _switching);
        expect(await from('https://app.test', 'app.test'), _forbidden);
        expect(
          await from('http://app.test', 'app.test', 'https'),
          _switching,
        );
        expect(await from('http://app.test:8080', 'app.test'), _forbidden);
        expect(await from('http://app.test.evil', 'app.test'), _forbidden);
        expect(await from('http://evil.test', 'app.test'), _forbidden);
      });

      test('keeps the list a route names, and * for any origin', () async {
        final self = 'http://127.0.0.1:${server.port}';

        expect(
          await _handshake(server, '/listed', {'origin': 'https://app.test'}),
          _switching,
        );
        expect(
          await _handshake(server, '/listed', {'origin': self}),
          _forbidden,
        );
        expect(
          await _handshake(server, '/anywhere', {
            'origin': 'https://evil.test',
          }),
          _switching,
        );
      });
    },
  );

  group(
    'Subscription limits',
    () {
      test('closes with 4429 a socket past maxMessagesPerSecond', () async {
        final socket = await _open(server, '/hasty');
        final replies = <Object?>[];
        final done = socket.listen(replies.add).asFuture<void>();

        for (var i = 0; i < 20; i++) {
          socket.add('$i');
        }
        await done.timeout(const Duration(seconds: 5));

        expect(socket.closeCode, Subscription.tooManyMessagesCode);
        expect(replies.length, lessThanOrEqualTo(5));
      });

      test('answers every message of a client within the rate', () async {
        final socket = await _open(server, '/hasty');
        final replies = StreamIterator(socket);

        for (var round = 0; round < 3; round++) {
          for (var i = 0; i < 4; i++) {
            socket.add('$i');
          }
          for (var i = 0; i < 4; i++) {
            expect(await replies.moveNext(), isTrue);
          }
          await Future<void>.delayed(const Duration(milliseconds: 900));
        }

        expect(socket.closeCode, isNull);
      });

      test('refuses with 429 a caller past maxSocketsPerCaller', () async {
        final ana = {'x-account': 'ana'};
        final first = await _open(server, '/few', headers: ana);
        await _open(server, '/few', headers: ana);

        expect(await _closeOfOpening(server, '/few', ana), 4429);
        expect(
          await _handshake(server, '/few', {'x-account': 'bob'}),
          _switching,
        );
        expect(
          await _closeOfOpening(server, '/few', {'x-account': 'bob'}),
          isNull,
        );

        await first.close();
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        int? code = 4429;
        while (code != null && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          code = await _closeOfOpening(server, '/few', ana);
        }
        expect(code, isNull);
      });

      test(
        'counts the sockets of an anonymous caller on its address',
        () async {
          await _open(server, '/few');
          await _open(server, '/few');

          expect(await _closeOfOpening(server, '/few'), 4429);
        },
      );

      test('closes with 4503 a socket older than maxSocketAge', () async {
        final socket = await _open(server, '/brief');
        final watch = Stopwatch()..start();

        await socket.drain<void>().timeout(const Duration(seconds: 5));

        expect(socket.closeCode, Subscription.goingAwayCode);
        expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      });

      test(
        'closes a socket whose client reads slower than events come',
        () async {
          final raw = await Socket.connect('127.0.0.1', server.port);
          addTearDown(raw.destroy);
          raw
            ..write(
              'GET /followed HTTP/1.1\r\nhost: 127.0.0.1:${server.port}\r\n'
              'upgrade: websocket\r\nconnection: Upgrade\r\n'
              'sec-websocket-key: dGhlIHNhbXBsZSBub25jZQ==\r\n'
              'sec-websocket-version: 13\r\n\r\n',
            )
            ..listen(null).pause();
          while (hub.followedTopics < 1) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          final event = {'text': 'x' * (60 * 1024)};

          for (var i = 0; i < 2000 && hub.followedTopics > 0; i++) {
            await hub.publish(Topic('feed'), event);
            if (i % 16 == 0) await Future<void>.delayed(Duration.zero);
          }

          expect(hub.followedTopics, 0);
        },
      );

      test('keeps a socket whose client reads every event', () async {
        final socket = await _open(server, '/followed');
        final received = <Object?>[];
        socket.listen(received.add);
        while (hub.followedTopics < 1) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }

        for (var i = 0; i < 200; i++) {
          await hub.publish(Topic('feed'), {'text': 'x' * 8 * 1024});
          if (i % 8 == 0) await Future<void>.delayed(Duration.zero);
        }
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (received.length < 201 && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }

        expect(received.first, '{"type":"open"}');
        expect(received, hasLength(201));
        expect(socket.closeCode, isNull);
      });
    },
  );

  test('answers an error to a message nested too deep or too wide, and '
      'keeps the socket open', () async {
    final socket = await _open(server, '/echo');
    final frames = StreamIterator(socket);
    Future<String> next() async {
      expect(
        await frames.moveNext().timeout(const Duration(seconds: 5)),
        isTrue,
      );
      return frames.current as String;
    }

    expect(await next(), '{"type":"open"}');
    socket.add('${'[' * 129}${']' * 129}');
    final deep = await next();
    socket.add(jsonEncode({for (var i = 0; i < 1001; i++) 'k$i': i}));
    final wide = await next();
    socket.add('"still here"');
    final echoed = await next();

    expect(deep, allOf(contains('invalid'), contains('nests deeper')));
    expect(wide, allOf(contains('invalid'), contains('1000')));
    expect(echoed, contains('still here'));
    expect(socket.closeCode, isNull);
  });
}
