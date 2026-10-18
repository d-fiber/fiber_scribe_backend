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
import 'package:scribe/testing.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:test/test.dart';

import '../../support/engine_mode.dart';
import '../../support/serving.dart';

final class _Output implements Stdout {
  final StringBuffer written = StringBuffer();

  @override
  void write(Object? object) => written.write(object);

  @override
  void writeln([Object? object = '']) => written.writeln(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      written.writeAll(objects, separator);

  @override
  void add(List<int> data) => written.write(utf8.decode(data));

  @override
  Object? noSuchMethod(Invocation invocation) => null;
}

Future<T> _capturingOutput<T>(_Output output, Future<T> Function() body) {
  return IOOverrides.runZoned(
    body,
    stdout: () => output,
    stderr: () => output,
  );
}

Future<String> _exchange(int port, String request) async {
  final socket = await Socket.connect('127.0.0.1', port);
  socket.write(request);
  final received = <int>[];
  final done = Completer<void>();
  socket.listen(
    (bytes) {
      received.addAll(bytes);
      final text = utf8.decode(received, allowMalformed: true);
      final head = text.indexOf('\r\n\r\n');
      final length = RegExp(
        r'content-length: (\d+)',
        caseSensitive: false,
      ).firstMatch(text);
      if (head >= 0 &&
          length != null &&
          received.length >= head + 4 + int.parse(length.group(1)!) &&
          !done.isCompleted) {
        done.complete();
      }
    },
    onDone: () {
      if (!done.isCompleted) done.complete();
    },
    onError: (Object _) {
      if (!done.isCompleted) done.complete();
    },
  );
  await done.future.timeout(const Duration(seconds: 5));
  socket.destroy();
  return utf8.decode(received, allowMalformed: true);
}

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('condition never held');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<({String text, bool closed, Duration elapsed})> _dripping(
  int port,
  String head, {
  List<int> drop = const [0x41],
}) async {
  final watch = Stopwatch()..start();
  final socket = await Socket.connect('127.0.0.1', port);
  final received = <int>[];
  var closed = false;
  final done = socket
      .listen(received.addAll)
      .asFuture<void>()
      .then((_) => closed = true, onError: (Object _) => closed = true);
  socket.write(head);
  final drip = Timer.periodic(
    const Duration(milliseconds: 100),
    (_) => socket.add(drop),
  );
  try {
    await done.timeout(const Duration(seconds: 6), onTimeout: () => false);
  } finally {
    drip.cancel();
    socket.destroy();
  }
  return (
    text: utf8.decode(received, allowMalformed: true),
    closed: closed,
    elapsed: watch.elapsed,
  );
}

void main() {
  group('serve', () {
    test('names neither itself nor the old XSS filter by default', () async {
      final server = await serve(
        (context) => Response(),
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => server.close(force: true));
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final response = await (await client.get(
        '127.0.0.1',
        server.port,
        '/',
      )).close();
      await response.drain<void>();

      expect(response.headers.value('x-powered-by'), isNull);
      expect(response.headers.value('x-xss-protection'), '0');
    });

    test('answers a misaddressed request without the old XSS filter', () async {
      final server = await serve(
        (context) => Response(),
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => server.close(force: true));
      final socket = await Socket.connect('127.0.0.1', server.port);
      socket.write(
        'GET / HTTP/1.1\r\nHost: y/admin?\r\nConnection: close\r\n\r\n',
      );

      final text = (await utf8.decodeStream(socket)).toLowerCase();

      expect(text, startsWith('http/1.1 400'));
      expect(text, contains('x-xss-protection: 0\r\n'));
      expect(text, isNot(contains('x-powered-by')));
    });

    test('sends the X-Powered-By header it is given', () async {
      final custom = await send(
        (context) => Response(),
        'GET',
        '/',
        poweredByHeader: 'me',
      );

      expect(custom.headers['x-powered-by'], 'me');
    });

    test(
      'logs the failure of a handler masked, in the log of scribe',
      () async {
        final log = LogRecorder();
        Logger.configure(sink: log.call, format: LogFormat.json);
        addTearDown(Logger.reset);

        final reply = await send(
          (context) => throw StateError('db at postgres://app:hunter2@db/x'),
          'GET',
          '/fails',
        );

        expect(reply.status, 500);
        expect(log.entries.single['message'], contains('500'));
        expect(log.lines.single, isNot(contains('hunter2')));
      },
    );

    test(
      'logs an error a route leaves unawaited, masked, and writes nothing '
      'raw',
      () async {
        final log = LogRecorder();
        Logger.configure(sink: log.call, format: LogFormat.json);
        addTearDown(Logger.reset);
        final output = _Output();

        final reply = await _capturingOutput(
          output,
          () => send(
            (context) {
              unawaited(
                Future<void>(
                  () => throw StateError('db at postgres://app:hunter2@db/x'),
                ),
              );
              return Response(body: 'answered');
            },
            'GET',
            '/later?token=abc123',
          ),
        );
        await _until(() => log.lines.isNotEmpty);

        expect(reply.body, 'answered');
        expect(log.entries.single['message'], contains('escaped'));
        expect(log.lines.single, isNot(contains('hunter2')));
        expect('${output.written}', isEmpty);
      },
    );

    test(
      'logs a handler that answers a request it handed over, without its '
      'headers',
      () async {
        final log = LogRecorder();
        Logger.configure(sink: log.call, format: LogFormat.json);
        addTearDown(Logger.reset);
        final output = _Output();
        final server = await _capturingOutput(
          output,
          () => serve(
            fromShelfHandler((request) {
              try {
                request.hijack((channel) => channel.sink.close());
              } on shelf.HijackException {
                return shelf.Response.ok(
                  'late',
                  headers: {'set-cookie': 'session=hunter2'},
                );
              }
            }),
            InternetAddress.loopbackIPv4,
            0,
          ),
        );
        addTearDown(() => server.close(force: true));

        final raw = await Socket.connect('127.0.0.1', server.port);
        addTearDown(raw.destroy);
        raw.write('GET /handed?token=abc123 HTTP/1.1\r\nHost: x\r\n\r\n');
        await raw.drain<void>();
        await _until(() => log.lines.isNotEmpty);

        expect(log.entries.single['message'], contains('handed over'));
        expect(log.entries.single['path'], '/handed');
        expect(log.lines.single, isNot(contains('hunter2')));
        expect(log.lines.single, isNot(contains('abc123')));
        expect('${output.written}', isEmpty);
      },
      skip: shelfOnly('a request the engine received cannot be handed over'),
    );

    test(
      'answers 400, without a word on the standard error, to a request '
      'whose forwarded address cannot be read or names another path',
      () async {
        final output = _Output();
        final paths = <String>[];
        final server = await _capturingOutput(
          output,
          () => serve(
            (context) {
              paths.add(context.request.uri.path);
              return Response(body: 'served');
            },
            InternetAddress.loopbackIPv4,
            0,
          ),
        );
        addTearDown(() => server.close(force: true));
        Future<String> raw(String headers) async {
          final socket = await Socket.connect('127.0.0.1', server.port);
          socket.write(
            'GET /public HTTP/1.1\r\n${headers}Connection: close\r\n\r\n',
          );
          return utf8.decodeStream(socket);
        }

        final chained = await raw(
          'Host: a\r\nX-Forwarded-Proto: https, http\r\n',
        );
        final smuggled = await raw('Host: a\r\nX-Forwarded-Host: x/admin?\r\n');
        final hosted = await raw('Host: y/admin?\r\n');
        final scheme = await raw('Host: a\r\nX-Forwarded-Proto: ftp\r\n');
        final proxied = await raw('Host: a\r\nX-Forwarded-Proto: https\r\n');

        expect(
          [chained, smuggled, hosted, scheme],
          everyElement(startsWith('HTTP/1.1 400')),
        );
        expect(proxied, startsWith('HTTP/1.1 200'));
        expect(paths, ['/public']);
        expect(output.written.toString(), isEmpty);
      },
      skip: shelfOnly(
        'the engine never builds the path from the headers, and answers a bad Host 400 itself',
      ),
    );

    group('a body nothing reads outside requestScope', () {
      late Duration defaultTimeout;

      setUp(() {
        defaultTimeout = Request.defaultBodyTimeout;
        Request.defaultBodyTimeout = const Duration(milliseconds: 500);
      });

      tearDown(() => Request.defaultBodyTimeout = defaultTimeout);

      test('is cut off past the default deadline when sent a byte at a '
          'time', () async {
        final server = await serve(
          (context) => Response(body: 'live'),
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => server.close(force: true));

        final exchange = await _dripping(
          server.port,
          'POST /_health/live HTTP/1.1\r\nHost: x\r\n'
          'Content-Length: 1000000\r\n\r\n',
        );

        expect(exchange.closed, isTrue);
        expect(exchange.elapsed, lessThan(const Duration(seconds: 3)));
      });

      test('is cut off past the default deadline when sent in chunks a '
          'byte at a time, inside requestScope or not', () async {
        final bare = await serve(
          (context) => Response(body: 'live'),
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => bare.close(force: true));
        final scoped = await serve(
          const Pipeline()
              .addMiddleware(requestScope())
              .addHandler((context) => Response(body: 'route')),
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => scoped.close(force: true));

        for (final server in [bare, scoped]) {
          final exchange = await _dripping(
            server.port,
            'GET /_health/live HTTP/1.1\r\nHost: x\r\n'
            'Transfer-Encoding: chunked\r\n\r\n',
            drop: utf8.encode('1\r\nA\r\n'),
          );

          expect(exchange.closed, isTrue);
          expect(exchange.elapsed, lessThan(const Duration(seconds: 3)));
        }
      });

      test('keeps the connection when the body arrives at once', () async {
        final server = await serve(
          (context) => Response(body: 'live'),
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => server.close(force: true));
        final socket = await Socket.connect('127.0.0.1', server.port);
        addTearDown(socket.destroy);

        const request = 'POST / HTTP/1.1\r\nHost: x\r\nContent-Length: 5\r\n';
        socket.write(
          '$request\r\nhello${request}Connection: close\r\n\r\nhello',
        );
        final text = await utf8.decodeStream(socket);

        expect('HTTP/1.1 200'.allMatches(text), hasLength(2));
      });

      test(
        'is not read before the 400 of a misaddressed request',
        () async {
          final server = await serve(
            (context) => Response(body: 'served'),
            InternetAddress.loopbackIPv4,
            0,
          );
          addTearDown(() => server.close(force: true));

          final exchange = await _dripping(
            server.port,
            'POST / HTTP/1.1\r\nHost: a\r\nX-Forwarded-Host: x/admin?\r\n'
            'Content-Length: 1000000\r\n\r\n',
          );

          expect(exchange.text, startsWith('HTTP/1.1 400'));
          expect(exchange.closed, isTrue);
          expect(exchange.elapsed, lessThan(const Duration(seconds: 3)));
        },
        skip: shelfOnly(
          'the engine never builds the path from the headers, and answers a bad Host 400 itself',
        ),
      );

      test(
        'is not read before the 503 of a server at its cap',
        () async {
          final release = Completer<void>();
          final server = await serve(
            (context) async {
              if (context.request.uri.path == '/slow') await release.future;
              return Response(body: 'done');
            },
            InternetAddress.loopbackIPv4,
            0,
            maxConcurrentRequests: 1,
          );
          addTearDown(() => server.close(force: true));
          final client = HttpClient();
          addTearDown(() => client.close(force: true));
          final slow = client
              .get('127.0.0.1', server.port, '/slow')
              .then((request) => request.close());
          await Future<void>.delayed(const Duration(milliseconds: 100));

          final exchange = await _dripping(
            server.port,
            'POST /fast HTTP/1.1\r\nHost: x\r\n'
            'Content-Length: 1000000\r\n\r\n',
          );
          release.complete();
          await (await slow).drain<void>();

          expect(exchange.text, startsWith('HTTP/1.1 503'));
          expect(exchange.closed, isTrue);
          expect(exchange.elapsed, lessThan(const Duration(milliseconds: 400)));
        },
        skip: shelfOnly(
          'the engine reads and drops the body of its 503 for two seconds, so the client reads the answer',
        ),
      );
    });

    test(
      'closes a connection whose headers never end',
      () async {
        final server = await serve(
          (context) => Response(),
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => server.close(force: true));

        expect(server.idleTimeout, const Duration(minutes: 2));
        server.idleTimeout = const Duration(milliseconds: 200);
        final raw = await Socket.connect('127.0.0.1', server.port);
        addTearDown(raw.destroy);
        raw.write('GET / HTTP/1.1\r\nHost: x\r\nX-Slow: ');

        await raw.drain<void>().timeout(const Duration(seconds: 3));
      },
      skip: shelfOnly('the engine bounds the arrival of the head itself'),
    );

    test(
      'answers 503 past its concurrent requests, and serves again once one '
      'is done',
      () async {
        final release = Completer<void>();
        final server = await serve(
          (context) async {
            if (context.request.uri.path == '/slow') await release.future;
            return Response(body: 'done');
          },
          InternetAddress.loopbackIPv4,
          0,
          maxConcurrentRequests: 1,
        );
        addTearDown(() => server.close(force: true));
        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        Future<HttpClientResponse> get(String path) =>
            client.get('127.0.0.1', server.port, path).then((r) => r.close());

        final slow = get('/slow');
        await Future<void>.delayed(const Duration(milliseconds: 100));
        final refused = await get('/fast');
        await refused.drain<void>();
        release.complete();
        final first = await slow;
        await first.drain<void>();
        final after = await get('/fast');

        expect(refused.statusCode, 503);
        expect(refused.headers.value('retry-after'), '1');
        expect(first.statusCode, 200);
        expect(await utf8.decodeStream(after), 'done');
      },
    );

    test(
      'keeps counting a request past its deadline until its route '
      'settles',
      () async {
        final release = Completer<void>();
        final settled = Completer<void>();
        final server = await serve(
          const Pipeline()
              .addMiddleware(
                requestDeadline(after: const Duration(milliseconds: 200)),
              )
              .addHandler((context) async {
                if (context.request.uri.path == '/hangs') {
                  await release.future;
                  settled.complete();
                }
                return Response(body: 'done');
              }),
          InternetAddress.loopbackIPv4,
          0,
          maxConcurrentRequests: 1,
        );
        addTearDown(() => server.close(force: true));
        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        Future<(int, String)> get(String path) async {
          final response = await (await client.get(
            '127.0.0.1',
            server.port,
            path,
          )).close();
          return (response.statusCode, await utf8.decodeStream(response));
        }

        final late = await get('/hangs');
        final whileRunning = await get('/fast');
        release.complete();
        await settled.future;
        await Future<void>.delayed(Duration.zero);
        final afterward = await get('/fast');

        expect(late.$1, 503);
        expect(late.$2, contains('unavailable'));
        expect(whileRunning, (503, 'Service Unavailable'));
        expect(afterward, (200, 'done'));
      },
      skip: shelfOnly(
        'the engine holds the place of a late route under its own deadline',
      ),
    );

    test(
      'answers a Host it cannot read 400 with the JSON of the engine',
      () async {
        final server = await serve(
          (context) => Response(body: 'routed'),
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => server.close(force: true));

        final answer = await _exchange(
          server.port,
          'GET / HTTP/1.1\r\nHost: x/admin?\r\nConnection: close\r\n\r\n',
        );

        expect(answer, startsWith('HTTP/1.1 400'));
        expect(
          answer,
          endsWith(
            '{"error":{"kind":"invalid","message":"The request cannot be read."}}',
          ),
        );
      },
      skip: engineOnly('dart:io reads the Host before scribe'),
    );

    test(
      'answers an opening its handler does not take as a plain request',
      () async {
        final server = await serve(
          (context) => Response(body: 'routed'),
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => server.close(force: true));

        final answer = await _exchange(
          server.port,
          'GET / HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\n'
          'Upgrade: websocket\r\nSec-WebSocket-Version: 13\r\n'
          'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n',
        );

        expect(answer, startsWith('HTTP/1.1 200'));
        expect(answer, endsWith('routed'));
      },
    );

    test(
      'answers 500 when a handler says it took the request over without '
      'opening a socket',
      () async {
        final server = await serve(
          (context) => throw const shelf.HijackException(),
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => server.close(force: true));

        final answer = await _exchange(
          server.port,
          'GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n',
        );

        expect(answer, startsWith('HTTP/1.1 500'));
      },
    );

    test('refuses a cap of concurrent requests under one', () async {
      await expectLater(
        serve(
          (context) => Response(),
          InternetAddress.loopbackIPv4,
          0,
          maxConcurrentRequests: 0,
        ),
        throwsArgumentError,
      );
    });

    test('answers 500 when the handler throws, and keeps serving', () async {
      final reply = await send(
        (context) => throw StateError('boom'),
        'GET',
        '/',
      );

      expect(reply.status, 500);
    });

    test('answers 500 to a header dart:io cannot send, at once', () async {
      final refused = <Map<String, Object>>[
        {'x-next': '/a\r\nset-cookie: session=forged'},
        {'content-disposition': 'attachment; filename="café.pdf"'},
        {
          'x-list': ['ok', 'nul\u0000'],
        },
        {'bad name': 'value'},
      ];
      for (final headers in refused) {
        final reply = await send(
          (context) => Response(body: 'hidden', headers: headers),
          'GET',
          '/',
        ).timeout(const Duration(seconds: 5));

        expect(reply.status, 500, reason: '$headers');
        expect(reply.body, isNot(contains('hidden')), reason: '$headers');
        expect(reply.headers.containsKey('set-cookie'), isFalse);
      }
    });

    test('sends a header with a tab and visible ASCII as it is', () async {
      final reply = await send(
        (context) => Response(headers: {'x-v': 'a\tb ~!'}),
        'GET',
        '/',
      );

      expect(reply.status, 200);
      expect(reply.headers['x-v'], 'a\tb ~!');
    });

    test('exposes the connection the request came on', () async {
      final reply = await send(
        (context) {
          final info = context.request.connectionInfo;
          return Response(body: info.remoteAddress.address);
        },
        'GET',
        '/',
      );

      expect(reply.body, InternetAddress.loopbackIPv4.address);
    });

    test(
      'answers a handler built from shelf, through a scribe middleware',
      () async {
        final handler =
            fromShelfHandler(
              (request) => shelf.Response.ok('shelf ${request.url}'),
            ).use(
              fromShelfMiddleware(
                (inner) => (request) async {
                  final response = await inner(request);
                  return response.change(headers: {'x-from': 'shelf'});
                },
              ),
            );

        final reply = await send(handler, 'GET', '/a');

        expect(reply.body, 'shelf a');
        expect(reply.headers['x-from'], 'shelf');
      },
    );

    test('requestLogger writes one line per request', () async {
      final lines = <String>[];
      Handler handler = (context) => Response(statusCode: 204);
      handler = handler.use(
        requestLogger(logger: (message, isError) => lines.add(message)),
      );

      await send(handler, 'GET', '/logged');

      expect(lines, [
        allOf(contains('GET'), contains('[204]'), contains('/logged')),
      ]);
    });

    test('requestLogger masks the secrets a query carries', () async {
      final lines = <String>[];
      Handler handler = (context) => Response(statusCode: 204);
      handler = handler.use(
        requestLogger(logger: (message, isError) => lines.add(message)),
      );

      await send(handler, 'GET', '/live?access_token=abc123&page=2');

      expect(lines, [
        allOf(
          contains('/live?access_token=[redacted]&page=2'),
          isNot(contains('abc123')),
        ),
      ]);
    });

    test('requestLogger writes a JSON line of the log by default', () async {
      final log = LogRecorder();
      Logger.configure(sink: log.call);
      addTearDown(Logger.reset);
      Handler handler = (context) => Response(statusCode: 204);
      handler = handler.use(requestLogger());

      await send(handler, 'GET', '/live?access_token=abc123&page=2');

      expect(log.lines, hasLength(1));
      expect(log.lines.single, isNot(contains('abc123')));
      final entry = log.entries.single;
      expect(entry['severity'], 'INFO');
      expect(entry['scope'], 'http:access');
      expect(entry['message'], 'request answered');
      expect(entry['method'], 'GET');
      expect(entry['path'], '/live?access_token=[redacted]&page=2');
      expect(entry['status'], 204);
      expect(entry['duration_ms'], isA<num>());
    });

    test('requestLogger writes the failure of a handler as an error line of '
        'the log by default, masked', () async {
      final log = LogRecorder();
      Logger.configure(sink: log.call);
      addTearDown(Logger.reset);
      Handler handler = (context) => throw StateError('password=hunter2');
      handler = handler.use(requestLogger());

      final reply = await send(handler, 'GET', '/fails?token=abc123');

      expect(reply.status, 500);
      final failures = [
        for (final entry in log.entries)
          if (entry['scope'] == 'http:access') entry,
      ];
      expect(failures, hasLength(1));
      expect(failures.single['severity'], 'ERROR');
      expect(failures.single['path'], '/fails?token=[redacted]');
      expect(log.lines.join('\n'), isNot(contains('hunter2')));
      expect(log.lines.join('\n'), isNot(contains('abc123')));
    });

    test('requestLogger writes the error of a handler, masked', () async {
      final lines = <(String, bool)>[];
      Handler handler = (context) => throw StateError('password=hunter2');
      handler = handler.use(
        requestLogger(
          logger: (message, isError) => lines.add((message, isError)),
        ),
      );

      final reply = await send(handler, 'GET', '/fails?token=abc123');

      expect(reply.status, 500);
      expect(lines, hasLength(1));
      expect(lines.single.$2, isTrue);
      expect(
        lines.single.$1,
        allOf(
          contains('/fails?token=[redacted]'),
          contains('password=[redacted]'),
          isNot(contains('hunter2')),
          isNot(contains('abc123')),
        ),
      );
    });
  });
}
