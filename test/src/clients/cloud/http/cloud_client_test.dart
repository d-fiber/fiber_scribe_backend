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

import 'package:scribe/src/process/logging/trace_context.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../support/fake_endpoint.dart';

Future<Uri> _serve(Future<void> Function(HttpRequest request) handle) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen(handle);
  return Uri.parse('http://127.0.0.1:${server.port}/');
}

Matcher _tooLarge = throwsA(
  isA<CloudRefusal>().having(
    (refusal) => refusal.message,
    'message',
    contains('larger than'),
  ),
);

void main() {
  late CloudClient client;

  setUp(() => client = CloudClient(timeout: const Duration(milliseconds: 300)));
  tearDown(() => client.close());

  test('answers any status the server sends', () async {
    final endpoint = await FakeEndpoint.start(
      (_) async => (404, {'code': 'missing'}),
    );
    addTearDown(endpoint.close);
    final response = await client.send('GET', endpoint.uri('/x'));
    expect(response.status, 404);
    expect(response.json, {'code': 'missing'});
  });

  test('carries the trace of the request it is sent from, and none '
      'outside one', () async {
    final received = <String?>[];
    final uri = await _serve((request) async {
      received
        ..add(request.headers.value('traceparent'))
        ..add(request.headers.value('tracestate'));
      await request.response.close();
    });
    final trace = TraceContext.continuing(
      '00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01',
      'vendor=opaque',
    )!;

    await TraceContext.run(trace, () => client.send('GET', uri));
    await client.send('GET', uri);
    await TraceContext.run(
      trace,
      () => client.send('GET', uri, headers: {'traceparent': 'kept'}),
    );

    expect(received, [
      trace.traceparent,
      'vendor=opaque',
      null,
      null,
      'kept',
      null,
    ]);
  });

  test('throws when the connection is refused', () {
    expect(
      client.send('GET', Uri.parse('http://127.0.0.1:1/')),
      throwsA(isA<CloudUnavailable>()),
    );
  });

  test('throws when the answer takes longer than the timeout', () async {
    final endpoint = await FakeEndpoint.start((_) async {
      await Future<void>.delayed(const Duration(seconds: 1));
      return (200, null);
    });
    addTearDown(endpoint.close);
    expect(
      client.send('GET', endpoint.uri('/slow')),
      throwsA(isA<CloudTimeout>()),
    );
  });

  group('the size of an answer', () {
    test('refuses an answer announced larger than the call allows', () async {
      final uri = await _serve((request) async {
        request.response.add(List.filled(4096, 0x61));
        await request.response.close();
      });

      await expectLater(client.send('GET', uri, maxBytes: 1024), _tooLarge);
      expect(
        (await client.send('GET', uri, maxBytes: 4096)).bytes,
        hasLength(4096),
      );
    });

    test('refuses a chunked answer once it grows past the limit', () async {
      final uri = await _serve((request) async {
        request.response.bufferOutput = false;
        for (var chunk = 0; chunk < 64; chunk++) {
          request.response.add(List.filled(1024, 0x61));
          await request.response.flush();
        }
        await request.response.close();
      });

      await expectLater(client.send('GET', uri, maxBytes: 10000), _tooLarge);
    });

    test('refuses a compressed answer that inflates past the limit', () async {
      final bomb = gzip.encode(List.filled(64 * 1024 * 1024, 0));
      final uri = await _serve((request) async {
        request.response.headers.set('content-encoding', 'gzip');
        request.response.add(bomb);
        await request.response.close();
      });

      expect(bomb.length, lessThan(256 * 1024));
      await expectLater(
        client.send('GET', uri, maxBytes: 1024 * 1024),
        _tooLarge,
      );
    });

    test('allows sixteen mebibytes by default', () {
      expect(CloudClient.defaultMaxResponseBytes, 16 * 1024 * 1024);
    });
  });

  group('the connections to one host', () {
    test('never opens more than the cap at once', () async {
      var open = 0;
      var most = 0;
      final uri = await _serve((request) async {
        open++;
        most = most > open ? most : open;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        open--;
        await request.response.close();
      });
      final capped = CloudClient(maxConnectionsPerHost: 4);
      addTearDown(capped.close);

      await Future.wait([
        for (var call = 0; call < 40; call++) capped.send('GET', uri),
      ]);

      expect(most, 4);
    });

    test(
      'sends a call while a long poll holds every capped connection',
      () async {
        final released = Completer<void>();
        final uri = await _serve((request) async {
          if (request.uri.path == '/poll') await released.future;
          await request.response.close();
        });
        final capped = CloudClient(maxConnectionsPerHost: 1);
        addTearDown(capped.close);

        final poll = capped.poll(
          'GET',
          uri.resolve('/poll'),
          timeout: const Duration(seconds: 5),
        );
        final sent = await capped
            .send('GET', uri.resolve('/send'))
            .timeout(const Duration(seconds: 2));
        released.complete();

        expect(sent.status, 200);
        expect((await poll).status, 200);
      },
    );
  });

  group('ensureSuccess', () {
    Future<CloudResponse> answer(int status) async {
      final endpoint = await FakeEndpoint.start(
        (_) async => (status, {'message': 'no'}),
      );
      addTearDown(endpoint.close);
      return client.send('GET', endpoint.uri('/'));
    }

    test('reads a 429 or a 5xx as unavailable', () async {
      for (final status in [429, 503]) {
        final response = await answer(status);
        expect(
          () => response.ensureSuccess('the call'),
          throwsA(isA<CloudUnavailable>()),
          reason: 'status $status',
        );
      }
    });

    test('reads another failure as a refusal carrying its status', () async {
      final response = await answer(403);
      expect(
        () => response.ensureSuccess('the call'),
        throwsA(isA<CloudRefusal>().having((e) => e.status, 'status', 403)),
      );
    });
  });
}
