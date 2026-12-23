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
import 'package:fiber_scribe_backend/src/http/alchemy/alchemy.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/serving.dart';

final _site = p.join(Directory.current.path, 'test', 'src', 'http', 'alchemy', 'site');

/// The body [handler] answers to a GET of [path] sent from an address of
/// this machine that is not the loopback, so the request does not come
/// from this machine as alchemy sees it.
///
/// The addresses of a machine come and go: a tethered or Wi-Fi interface
/// loses its address for a few seconds as it reconnects, and the address
/// of a VPN may take no connection. Each address is tried in turn, and the
/// list is read again for up to 20 seconds until one of them reaches the
/// server.
Future<String> _getFromNetwork(Handler handler, String path) async {
  final server = await serve(handler, InternetAddress.anyIPv4, 0);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  var tried = <InternetAddress>[];
  try {
    while (DateTime.now().isBefore(deadline)) {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      tried = [
        for (final interface in interfaces)
          for (final address in interface.addresses)
            if (!address.isLoopback) address,
      ];
      for (final address in tried) {
        final HttpClientRequest request;
        try {
          request = await client.get(address.address, server.port, path);
        } on SocketException {
          continue;
        }
        request.headers.host = 'localhost';
        final response = await request.close();
        return await utf8.decodeStream(response);
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return fail('no network address of this machine reached the server in 20 seconds: $tried');
  } finally {
    client.close(force: true);
    await server.close(force: true);
  }
}

void main() {
  final handler = withAlchemy(
    (context) => Response(body: 'project'),
    site: _site,
  );

  group('withAlchemy', () {
    test('answers the page of alchemy at its path', () async {
      for (final path in ['/_alchemy', '/_alchemy/']) {
        final reply = await send(handler, 'GET', path);

        expect(reply.status, 200, reason: path);
        expect(reply.headers['content-type'], startsWith('text/html'));
        expect(reply.body, contains('<base href="/_alchemy/">'), reason: path);
      }
    });

    test('answers the compiled files below its path', () async {
      final reply = await send(
        handler,
        'GET',
        '/_alchemy/flutter_bootstrap.js',
      );

      expect(reply.status, 200);
      expect(
        reply.body,
        endsWith(
          '\n_flutter.loader.load({config: {canvasKitVariant: "full"}});\n',
        ),
      );
    });

    test('answers CanvasKit as WebAssembly, so it works offline', () async {
      final reply = await send(
        handler,
        'HEAD',
        '/_alchemy/canvaskit/canvaskit.wasm',
      );

      expect(reply.status, 200);
      expect(reply.headers['content-type'], 'application/wasm');
    });

    test(
      'is the project alone without a site, or with a missing one',
      () async {
        for (final site in [null, p.join(_site, 'missing')]) {
          final alone = withAlchemy(
            (context) => Response(body: 'project'),
            api: 49152,
            site: site,
          );

          expect(
            (await send(alone, 'GET', '/_alchemy/')).body,
            'project',
            reason: '$site',
          );
        }
      },
    );

    test('leaves every other path to the project', () async {
      for (final path in ['/', '/todos', '/_alchemyx', '/index.html']) {
        expect((await send(handler, 'GET', path)).body, 'project');
      }
    });

    test('leaves a path below it with no file to the project', () async {
      expect((await send(handler, 'GET', '/_alchemy/missing')).body, 'project');
    });

    test('never serves a file outside its folder', () async {
      final reply = await send(handler, 'GET', '/_alchemy/../pubspec.yaml');

      expect(reply.body, 'project');
    });

    test('answers every local name of the machine', () async {
      for (final host in ['localhost', '127.0.0.1', '[::1]']) {
        final reply = await send(
          handler,
          'GET',
          '/_alchemy/',
          headers: {'host': '$host:8080'},
        );

        expect(reply.body, contains('<base href="/_alchemy/">'), reason: host);
      }
    });

    test('leaves a request naming another host to the project', () async {
      for (final host in [
        'evil.example',
        'evil.example:8080',
        '192.168.1.20',
      ]) {
        final reply = await send(
          handler,
          'GET',
          '/_alchemy/',
          headers: {'host': host},
        );

        expect(reply.body, 'project', reason: host);
      }
    });

    test('leaves a request whose X-Forwarded-Host names this machine '
        'to the project', () async {
      for (final forwarded in ['localhost', '127.0.0.1']) {
        final reply = await send(
          handler,
          'GET',
          '/_alchemy/',
          headers: {
            'host': 'evil.example:8098',
            'x-forwarded-host': forwarded,
          },
        );

        expect(reply.body, 'project', reason: forwarded);
      }
    });

    test(
      'leaves a request sent by a page of another origin to the project',
      () async {
        for (final headers in [
          {'origin': 'http://evil.example'},
          {'origin': 'http://localhost:3000'},
          {'origin': 'null'},
          {'sec-fetch-site': 'cross-site'},
          {'sec-fetch-site': 'same-site'},
        ]) {
          final reply = await send(
            handler,
            'GET',
            '/_alchemy/',
            headers: {'host': 'localhost:8080', ...headers},
          );

          expect(reply.body, 'project', reason: '$headers');
        }
      },
    );

    test('answers a request its own page sends', () async {
      for (final headers in [
        {'origin': 'http://localhost:8080'},
        {'sec-fetch-site': 'same-origin'},
        {'sec-fetch-site': 'none'},
      ]) {
        final reply = await send(
          handler,
          'GET',
          '/_alchemy/',
          headers: {'host': 'localhost:8080', ...headers},
        );

        expect(
          reply.body,
          contains('<base href="/_alchemy/">'),
          reason: '$headers',
        );
      }
    });

    test('leaves a request from another address to the project', () async {
      expect(await _getFromNetwork(handler, '/_alchemy/'), 'project');
    });

    test('answers HEAD without a body', () async {
      final reply = await send(handler, 'HEAD', '/_alchemy/');

      expect(reply.status, HttpStatus.ok);
      expect(reply.body, isEmpty);
    });
  });

  group('the reserve of the development server', () {
    final handler = withAlchemy(
      (context) => RouteTable.routeNotFound,
      site: _site,
    );

    test('answers the page of alchemy to this machine', () async {
      final reply = await send(handler, 'GET', '/_alchemy/');

      expect(reply.body, contains('<base href="/_alchemy/">'));
    });

    test('answers 404 below alchemy to what it does not serve', () async {
      final missing = await send(handler, 'GET', '/_alchemy/missing');
      final otherHost = await send(
        handler,
        'GET',
        '/_alchemy/',
        headers: {'host': 'evil.example'},
      );

      expect(missing.status, HttpStatus.notFound);
      expect(otherHost.status, HttpStatus.notFound);
      expect(await _getFromNetwork(handler, '/_alchemy/'), missingBody);
    });
  });

  group('withAlchemy and the API of scribe_cli', () {
    test('answers 503 when scribe dev serves no API', () async {
      final reply = await send(handler, 'GET', '/_alchemy/api/variables');

      expect(reply.status, HttpStatus.serviceUnavailable);
      expect(reply.body, 'Run `scribe alchemy` to edit the project.');
    });

    test('passes a request under /_alchemy/api/ on as it came', () async {
      final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => api.close(force: true));
      api.listen((request) async {
        final body = await utf8.decodeStream(request);
        request.response
          ..statusCode = HttpStatus.created
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'method': request.method,
              'path': request.uri.path,
              'header': request.headers.value('x-scribe-alchemy'),
              'forwarded': request.headers.value('x-forwarded-host'),
              'body': body,
            }),
          );
        await request.response.close();
      });
      final forwarding = withAlchemy(
        (context) => Response(body: 'project'),
        api: api.port,
        site: _site,
      );

      final reply = await send(
        forwarding,
        'PUT',
        '/_alchemy/api/variables',
        headers: {'x-scribe-alchemy': '1', 'x-forwarded-host': 'localhost'},
        body: '{"values": {}}',
      );

      expect(reply.status, HttpStatus.created);
      expect(reply.headers['content-type'], startsWith('application/json'));
      expect(jsonDecode(reply.body), {
        'method': 'PUT',
        'path': '/_alchemy/api/variables',
        'header': '1',
        'forwarded': null,
        'body': '{"values": {}}',
      });
    });

    test('passes a stream of the API on as it comes', () async {
      final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => api.close(force: true));
      api.listen((request) async {
        request.response
          ..bufferOutput = false
          ..headers.contentType = ContentType('text', 'event-stream')
          ..write(': watching\n\n');
        await request.response.flush();
      });
      final server = await serve(
        withAlchemy(
          (context) => Response(body: 'project'),
          api: api.port,
          site: _site,
        ),
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => server.close(force: true));
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final request = await client.get(
        'localhost',
        server.port,
        '/_alchemy/api/watch',
      );
      request.headers.set('x-scribe-alchemy', '1');
      final response = await request.close();
      final first = await utf8.decoder.bind(response).first.timeout(const Duration(seconds: 5));

      expect(response.headers.contentType?.mimeType, 'text/event-stream');
      expect(first, ': watching\n\n', reason: 'the stream is still open');
    });

    test(
      'passes a WebSocket of the API on, with the header of the API',
      () async {
        final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => api.close(force: true));
        api.listen((request) async {
          final header = request.headers.value('x-scribe-alchemy');
          final socket = await WebSocketTransformer.upgrade(request);
          socket.add('header $header');
          await for (final message in socket) {
            if (message == 'close') {
              await socket.close(4500, 'failed');
            } else {
              socket.add('echo $message');
            }
          }
        });
        final server = await serve(
          withAlchemy(
            (context) => Response(body: 'project'),
            api: api.port,
            site: _site,
          ),
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => server.close(force: true));

        final page = await WebSocket.connect(
          'ws://localhost:${server.port}/_alchemy/api/watch',
          headers: {'origin': 'http://localhost:${server.port}'},
        );
        final messages = StreamIterator(page);
        Future<Object?> next() async {
          expect(
            await messages.moveNext().timeout(const Duration(seconds: 5)),
            isTrue,
          );
          return messages.current;
        }

        expect(await next(), 'header 1', reason: 'the relay names the API');
        page.add('hi');
        expect(await next(), 'echo hi');
        page.add('close');
        expect(await messages.moveNext(), isFalse);
        expect(
          page.closeCode,
          4500,
          reason: 'the code of the API reaches the page',
        );
      },
    );

    test('answers 502 when the API does not answer', () async {
      final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();
      final forwarding = withAlchemy(
        (context) => Response(body: 'project'),
        api: port,
        site: _site,
      );

      final reply = await send(forwarding, 'GET', '/_alchemy/api/variables');

      expect(reply.status, HttpStatus.badGateway);
    });

    test('keeps the API from another machine', () async {
      expect(
        await _getFromNetwork(handler, '/_alchemy/api/variables'),
        'project',
      );
    });
  });
}
