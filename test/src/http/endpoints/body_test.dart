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

import 'package:crypto/crypto.dart';
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:test/test.dart';

final class _Echo extends Post<Map<String, Object?>> {
  @override
  int get maxBodyBytes => 1024;

  @override
  Result<Map<String, Object?>> call(
    RequestContext<Map<String, Object?>> context,
  ) => Ok(context.body);
}

final class _Roomy extends Post<String> {
  @override
  int get maxBodyBytes => 4096;

  @override
  Result<int> call(RequestContext<String> context) => Ok(context.body.length);
}

final class _Hook extends Webhook<Map<String, Object?>> {
  @override
  int get maxBodyBytes => 1024;

  @override
  WebhookSignature get signature => const WebhookSignature.hmacSha256(
    header: 'x-signature',
    secret: 'BODY_HOOK_SECRET',
  );

  @override
  Result<String> call(RequestContext<Map<String, Object?>> context) => const Ok('handled');
}

final class _Standard extends Webhook<void> {
  @override
  WebhookSignature get signature => const WebhookSignature.standard('BODY_STANDARD_SECRET');

  @override
  Result<String> call(RequestContext<void> context) => const Ok('handled');
}

final class _OwnHook extends Post<void> {
  @override
  int get maxBodyBytes => 1024;

  @override
  AllowedCaller get caller => AllowedCaller.webhook;

  @override
  Future<bool> verify(RequestContext context) async {
    await context.request.body();
    return context.request.headers['x-signed'] == 'yes';
  }

  @override
  Result<String> call(RequestContext<void> context) => const Ok('handled');
}

final class _ReadsText extends Post<void> {
  @override
  int get maxBodyBytes => 1024;

  @override
  Future<Result<int>> call(RequestContext<void> context) async =>
      Ok((await context.provide<int>(() => 1).request.body()).length);
}

final class _ReadsBytes extends Post<void> {
  @override
  int get maxBodyBytes => 1024;

  @override
  Future<Result<int>> call(RequestContext<void> context) async {
    var length = 0;
    await for (final chunk in context.request.bytes()) {
      length += chunk.length;
    }
    return Ok(length);
  }
}

final class _ReadsForm extends Post<void> {
  @override
  int get maxBodyBytes => 1024;

  @override
  Future<Result<int>> call(RequestContext<void> context) async {
    final form = await context.request.formData();
    var length = 0;
    for (final file in form.files.values) {
      length += (await file.readAsBytes()).length;
    }
    return Ok(length);
  }
}

final class _Slow extends Post<String> {
  @override
  Duration get bodyTimeout => const Duration(milliseconds: 300);

  @override
  Result<int> call(RequestContext<String> context) => Ok(context.body.length);
}

final class _Ignores extends Post<void> {
  @override
  Result<String> call(RequestContext<void> context) => const Ok('ignored');
}

late HttpServer _server;

final class _Exchange {
  const _Exchange(this.text, {required this.isClosed, required this.elapsed});

  final String text;

  final bool isClosed;

  final Duration elapsed;
}

String _head(String path, int length, [String header = '']) =>
    'POST $path HTTP/1.1\r\nhost: localhost\r\n'
    '${header.isEmpty ? '' : '$header\r\n'}'
    'content-length: $length\r\n\r\n';

Future<_Exchange> _rawExchange(
  HttpServer server,
  List<String> parts, {
  Duration wait = const Duration(seconds: 5),
}) async {
  final watch = Stopwatch()..start();
  final socket = await Socket.connect('127.0.0.1', server.port);
  unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
  try {
    parts.map(utf8.encode).forEach(socket.add);
    final received = <int>[];
    var isClosed = false;
    await socket
        .listen(received.addAll)
        .asFuture<void>()
        .then((_) => isClosed = true, onError: (Object _) => isClosed = true)
        .timeout(wait, onTimeout: () => false);
    return _Exchange(
      utf8.decode(received, allowMalformed: true),
      isClosed: isClosed,
      elapsed: watch.elapsed,
    );
  } finally {
    socket.destroy();
  }
}

Future<int> _post(
  String path,
  List<int> body, {
  Map<String, String> headers = const {},
  bool chunked = false,
}) async {
  final client = HttpClient();
  try {
    final request = await client.post('127.0.0.1', _server.port, path);
    final requestHeaders = request.headers;
    headers.forEach(requestHeaders.set);
    if (chunked) {
      requestHeaders.chunkedTransferEncoding = true;
      for (var at = 0; at < body.length; at += 256) {
        request.add(body.sublist(at, (at + 256).clamp(0, body.length)));
      }
    } else {
      request
        ..contentLength = body.length
        ..add(body);
    }
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  } on SocketException {
    return -1;
  } on HttpException {
    return -1;
  } finally {
    client.close(force: true);
  }
}

String _hmacOf(List<int> body) => Hmac(sha256, utf8.encode('hook-key')).convert(body).toString();

void main() {
  setUpAll(() async {
    Environment.current = Environment({
      'BODY_HOOK_SECRET': 'hook-key',
      'BODY_STANDARD_SECRET': 'whsec_MfKQ9r8GKYqrTwjUPD8ILPZIo2LaLaSw',
    });
    final router = RouteTable([
      ScribeRoute('/echo', Endpoints([_Echo()])),
      ScribeRoute('/roomy', Endpoints([_Roomy()])),
      ScribeRoute('/hook', Endpoints([_Hook()])),
      ScribeRoute('/standard', Endpoints([_Standard()])),
      ScribeRoute('/own-hook', Endpoints([_OwnHook()])),
      ScribeRoute('/reads-text', Endpoints([_ReadsText()])),
      ScribeRoute('/reads-bytes', Endpoints([_ReadsBytes()])),
      ScribeRoute('/reads-form', Endpoints([_ReadsForm()])),
    ]);
    _server = await serve(router.call, InternetAddress.loopbackIPv4, 0);
  });

  tearDownAll(() => _server.close(force: true));

  group('the size of a body', () {
    test('refuses with 413 a declared length over maxBodyBytes', () async {
      final status = await _post('/echo', utf8.encode('{"a":"${'x' * 2000}"}'));

      expect(status, 413);
    });

    test('stops a chunked body as soon as it is over the bound', () async {
      final status = await _post(
        '/echo',
        utf8.encode('{"a":"${'x' * 4000}"}'),
        chunked: true,
      );

      expect(status, anyOf(413, -1));
    });

    test('takes a body within the bound of its route', () async {
      expect(await _post('/echo', utf8.encode('{"a":1}')), 200);
      expect(await _post('/roomy', utf8.encode('y' * 3000)), 200);
      expect(await _post('/roomy', utf8.encode('y' * 5000)), 413);
    });
  });

  group('the size of a body a route reads itself', () {
    for (final path in ['/reads-text', '/reads-bytes']) {
      test('$path refuses with 413 a declared length over the bound', () async {
        expect(await _post(path, utf8.encode('x' * 2000)), 413);
      });

      test('$path stops a chunked body over the bound', () async {
        final status = await _post(
          path,
          utf8.encode('x' * 4000),
          chunked: true,
        );

        expect(status, anyOf(413, -1));
      });

      test('$path reads a body within the bound', () async {
        expect(await _post(path, utf8.encode('x' * 1000)), 200);
      });
    }

    test('refuses a multipart form over the bound', () async {
      const boundary = 'scribe-boundary';
      final body = utf8.encode(
        '--$boundary\r\n'
        'content-disposition: form-data; name="file"; filename="a.txt"\r\n'
        '\r\n'
        '${'x' * 4000}\r\n'
        '--$boundary--\r\n',
      );
      final headers = {
        'content-type': 'multipart/form-data; boundary=$boundary',
      };

      expect(await _post('/reads-form', body, headers: headers), 413);
      expect(
        await _post('/reads-form', body, headers: headers, chunked: true),
        anyOf(413, -1),
      );
    });
  });

  group('the text of a body', () {
    test('refuses bytes that are not text in their charset with 400', () async {
      final status = await _post(
        '/echo',
        [
          0x7b,
          0x22,
          0x61,
          0x22,
          0x3a,
          0x22,
          0xff,
          0x22,
          0x7d,
        ],
        headers: {'content-type': 'application/json'},
      );

      expect(status, 400);
    });

    test('reads a body whose content type it cannot parse as UTF-8', () async {
      for (final type in ['application/json; charset', '???']) {
        final status = await _post(
          '/echo',
          utf8.encode('{"a":1}'),
          headers: {'content-type': type},
        );
        expect(status, 200, reason: type);
      }
    });
  });

  group('the body of a webhook', () {
    test('answers 401 to a body it cannot read as text', () async {
      final body = [0x7b, 0xff, 0x7d];

      expect(
        await _post('/hook', body, headers: {'x-signature': _hmacOf(body)}),
        401,
      );
    });

    test(
      'answers 401 without reading the body of an unsigned request',
      () async {
        expect(await _post('/hook', utf8.encode('x' * 5000)), 401);
      },
    );

    test('caps the body of a signed request', () async {
      final body = utf8.encode('{"a":"${'x' * 2000}"}');

      expect(
        await _post('/hook', body, headers: {'x-signature': _hmacOf(body)}),
        413,
      );
    });

    test('caps the body a webhook of its own verify reads', () async {
      final headers = {'x-signed': 'yes'};

      expect(
        await _post('/own-hook', utf8.encode('{}'), headers: headers),
        200,
      );
      expect(
        await _post('/own-hook', utf8.encode('x' * 5000), headers: headers),
        413,
      );
    });

    test('answers 401 to a timestamp out of the range of a date', () async {
      final status = await _post(
        '/standard',
        utf8.encode('{}'),
        headers: {
          'webhook-id': 'msg_1',
          'webhook-timestamp': '99999999999999',
          'webhook-signature': 'v1,eHg=',
        },
      );

      expect(status, 401);
    });
  });

  group('the time a body takes', () {
    late HttpServer server;
    late Duration defaultTimeout;

    setUpAll(() async {
      defaultTimeout = Request.defaultBodyTimeout;
      Request.defaultBodyTimeout = const Duration(milliseconds: 300);
      final router = RouteTable([
        ScribeRoute('/slow', Endpoints([_Slow()])),
        ScribeRoute('/ignores', Endpoints([_Ignores()])),
      ]);
      server = await serve(
        const Pipeline()
            .addMiddleware(requestScope())
            .addMiddleware(
              (handler) => (context) async {
                if (context.request.headers['x-read-first'] == 'yes') {
                  await context.request.body();
                }
                return handler(context);
              },
            )
            .addHandler(router.call),
        InternetAddress.loopbackIPv4,
        0,
      );
    });

    tearDownAll(() async {
      Request.defaultBodyTimeout = defaultTimeout;
      await server.close(force: true);
    });

    test('answers a body nothing reads, and keeps the connection', () async {
      final exchange = await _rawExchange(server, [
        '${_head('/ignores', 5)}hello',
        '${_head('/ignores', 5, 'connection: close')}hello',
      ]);

      expect('HTTP/1.1 200'.allMatches(exchange.text), hasLength(2));
    });

    test('bounds the body a middleware reads above the endpoints, and '
        'answers 413 without waiting for it', () async {
      final exchange = await _rawExchange(server, [
        _head('/ignores', Request.defaultMaxBodyBytes + 1, 'x-read-first: yes'),
      ]);

      expect(exchange.text, startsWith('HTTP/1.1 413'));
      expect(exchange.isClosed, isTrue);
    });
  });

  group('a raised bound above the endpoints', () {
    late HttpServer server;
    late int defaultBytes;

    setUpAll(() async {
      defaultBytes = Request.defaultMaxBodyBytes;
      Request.defaultMaxBodyBytes = 20 << 20;
      server = await serve(
        (context) async =>
            Response(body: '${await context.request.bytes().fold<int>(0, (count, chunk) => count + chunk.length)}'),
        InternetAddress.loopbackIPv4,
        0,
      );
    });

    tearDownAll(() async {
      Request.defaultMaxBodyBytes = defaultBytes;
      await server.close(force: true);
    });

    test('reaches the server past the 16 MiB of the engine', () async {
      // Arrange
      final body = Uint8List(17 << 20);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      // Act
      final request = await client.post('127.0.0.1', server.port, '/upload');
      request
        ..contentLength = body.length
        ..add(body);
      final response = await request.close();
      final text = await utf8.decodeStream(response);

      // Assert
      expect(response.statusCode, 200);
      expect(text, '${17 << 20}');
    });
  });
}
