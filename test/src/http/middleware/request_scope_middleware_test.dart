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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/testing.dart';

import '../../support/serving.dart';

void main() {
  group('requestScope', () {
    Response describe(RequestContext context) {
      final scope = RequestScope.current;
      return Response(
        body: switch (scope?.caller) {
          AuthenticatedCaller(:final id) => 'caller $id',
          null => 'no scope',
          _ => 'anonymous from ${scope!.ip}',
        },
      );
    }

    final pipeline = const Pipeline()
        .addMiddleware(requestScope())
        .addMiddleware(
          bearerAuthentication<AuthenticatedCaller>(
            authenticator: (context, token) async =>
                token == 'good' ? const AuthenticatedCaller(id: 'a1', role: 'user') : null,
            applies: (context) async => context.request.headers.containsKey('authorization'),
          ),
        );

    test('runs each request in a scope with its address', () async {
      final reply = await send(pipeline.addHandler(describe), 'GET', '/');

      expect(reply.body, 'anonymous from 127.0.0.1');
    });

    test('records the caller the authentication proved', () async {
      final reply = await send(
        pipeline.addHandler(describe),
        'GET',
        '/',
        headers: {'authorization': 'Bearer good'},
      );

      expect(reply.body, 'caller a1');
    });

    test('keeps the user agent of the client, cut to 256 characters', () async {
      final handler = pipeline.addHandler(
        (context) => Response(body: '${RequestScope.current?.userAgent}'),
      );
      final short = await send(
        handler,
        'GET',
        '/',
        headers: {'user-agent': 'Scribe/1.0'},
      );
      final long = await send(
        handler,
        'GET',
        '/',
        headers: {'user-agent': 'x' * 300},
      );

      expect(short.body, 'Scribe/1.0');
      expect(long.body, 'x' * 256);
    });

    test('leaves no scope outside the middleware', () async {
      expect((await send(describe, 'GET', '/')).body, 'no scope');
    });

    test('gives a request built in memory a new identifier and no address', () async {
      final handler = requestScope()((context) {
        final scope = RequestScope.current!;
        return Response(body: '${scope.requestId.isNotEmpty} ${scope.ip}');
      });

      final response = await handler(
        TestRequestContext(path: '/', headers: {'x-forwarded-for': '203.0.113.7'}).context,
      );

      expect(await response.body(), 'true null');
    });
  });

  group('requestScope correlation', () {
    const traceparent = '00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01';

    Handler correlated(Map<String, String> variables) {
      Environment.current = Environment(variables);
      addTearDown(() => Environment.current = Environment(const {}));
      return const Pipeline().addMiddleware(requestScope()).addHandler((
        context,
      ) {
        final trace = TraceContext.current!;
        return Response(
          body: '${context.requestId} ${trace.traceparent} ${trace.tracestate}',
        );
      });
    }

    test('keeps the request id and the trace a trusted proxy sent', () async {
      final reply = await send(
        correlated({'TRUSTED_PROXY_HOPS': '1'}),
        'GET',
        '/',
        headers: {
          'x-request-id': 'lb-7f3c.41e2:9',
          'traceparent': traceparent,
          'tracestate': 'vendor=abc',
        },
      );

      final [requestId, sent, state] = reply.body.split(' ');
      expect(requestId, 'lb-7f3c.41e2:9');
      expect(reply.headers['x-request-id'], 'lb-7f3c.41e2:9');
      expect(sent, startsWith('00-4bf92f3577b34da6a3ce929d0e0e4736-'));
      expect(sent, endsWith('-01'));
      expect(sent, isNot(contains('00f067aa0ba902b7')));
      expect(state, 'vendor=abc');
    });

    test('ignores the request id and the trace a client sent straight to '
        'the server', () async {
      final reply = await send(
        correlated(const {}),
        'GET',
        '/',
        headers: {'x-request-id': 'forged', 'traceparent': traceparent},
      );

      final [requestId, sent, state] = reply.body.split(' ');
      expect(requestId, isNot('forged'));
      expect(reply.headers['x-request-id'], requestId);
      expect(sent, isNot(contains('4bf92f3577b34da6a3ce929d0e0e4736')));
      expect(state, 'null');
    });

    test('replaces a request id a trusted proxy sent too long or with a '
        'character outside its set', () async {
      Future<String?> idFor(String sent) async {
        final reply = await send(
          correlated({'TRUSTED_PROXY_HOPS': '1'}),
          'GET',
          '/',
          headers: {'x-request-id': sent},
        );
        return reply.headers['x-request-id'];
      }

      expect(await idFor('a' * 64), 'a' * 64);
      expect(await idFor('a' * 65), isNot('a' * 65));
      expect(await idFor('a"b'), isNot('a"b'));
      expect(await idFor('a/b'), isNot('a/b'));
    });

    test(
      'writes the trace and the span of the request on its log lines',
      () async {
        final log = LogRecorder();
        Logger.configure(sink: log.call, format: LogFormat.json);
        addTearDown(Logger.reset);
        Environment.current = Environment({'TRUSTED_PROXY_HOPS': '1'});
        addTearDown(() => Environment.current = Environment(const {}));
        final handler = const Pipeline().addMiddleware(requestScope()).addHandler(
          (context) {
            const Logger('test:trace').info('served');
            return Response(body: TraceContext.current!.spanId);
          },
        );

        final reply = await send(
          handler,
          'GET',
          '/',
          headers: {'traceparent': traceparent},
        );

        final entry = log.entries.single;
        expect(entry['trace_id'], '4bf92f3577b34da6a3ce929d0e0e4736');
        expect(entry['span_id'], reply.body);
        expect(entry['request_id'], reply.headers['x-request-id']);
      },
    );
  });
}
