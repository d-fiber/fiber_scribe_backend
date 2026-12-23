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

import 'package:engine/engine.dart' as engine;
import 'package:fiber_scribe_backend/src/http/runtime.dart';
import 'package:test/test.dart';

final class _Echo extends Subscription {
  @override
  List<String> get allowedOrigins => ['https://app.example'];

  @override
  Object? receive(ReceiveContext<Object?> context) => context.message;
}

ScribeRoute get _live => ScribeRoute(
  '/live',
  Endpoints([Subscription.typed(_Echo(), (route) => route.receive)]),
);

Future<EngineHttpServer> _start() async {
  final table = engineTableOf([_live], wrap: (handler) => handler);
  final routes = table.routes;
  final handlers = table.handlers;
  final server = startEngine(
    settings: const engine.EngineSettings(
      address: '127.0.0.1',
      port: 0,
      accessLog: false,
    ),
    routes: routes,
    dispatch: EngineDispatch(handlers),
    address: InternetAddress.loopbackIPv4,
  );
  addTearDown(() => server.close(force: true));
  return server;
}

void main() {
  test('a Subscription is a socket route of the engine, with its bounds', () {
    final [route] = engineRoutesOf(_live);

    expect(route.toJson()['websocket'], {
      'allowedOrigins': ['https://app.example'],
      'protocols': ['scribe'],
      'pingIntervalMs': 15000,
      'maxMessageBytes': 64 * 1024,
    });
  });

  test('a Subscription served from the table of the engine opens, '
      'answers, and keeps the pages of other origins out', () async {
    final server = await _start();
    final url = 'ws://127.0.0.1:${server.port}/live';

    final socket = await WebSocket.connect(
      url,
      protocols: ['scribe'],
      headers: {'origin': 'https://app.example'},
    );
    final frames = StreamIterator(socket);
    expect(await frames.moveNext(), isTrue);
    expect(jsonDecode(frames.current as String), {'type': 'open'});
    expect(socket.protocol, 'scribe');
    socket.add('"hi"');
    expect(await frames.moveNext(), isTrue);
    expect(jsonDecode(frames.current as String), {
      'type': 'reply',
      'data': 'hi',
    });
    await socket.close();

    await expectLater(
      WebSocket.connect(url, headers: {'origin': 'https://evil.example'}),
      throwsA(isA<WebSocketException>()),
    );
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final plain = await (await client.get(
      '127.0.0.1',
      server.port,
      '/live',
    )).close();
    expect(plain.statusCode, 404, reason: 'the engine answers a plain request');
  });
}
