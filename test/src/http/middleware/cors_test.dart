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

import 'package:scribe/scribe.dart';
import 'package:test/test.dart';

import '../../support/serving.dart';

const _app = 'https://app.example.com';

Handler _serving(String origins) {
  Environment.current = Environment({'CORS_ORIGINS': origins});
  return const Pipeline()
      .addMiddleware(cors())
      .addHandler(
        (context) => Response(body: 'route', headers: {'vary': 'Accept'}),
      );
}

void main() {
  tearDown(() => Environment.current = Environment({}));

  group('cors', () {
    test('lets a listed origin read the answer with credentials', () async {
      final reply = await send(
        _serving('$_app, http://localhost:3000'),
        'GET',
        '/',
        headers: {'origin': _app},
      );

      expect(reply.body, 'route');
      expect(reply.headers['access-control-allow-origin'], _app);
      expect(reply.headers['access-control-allow-credentials'], 'true');
      expect(reply.headers['access-control-expose-headers'], contains('etag'));
      expect(reply.headers['vary'], 'Accept, Origin');
    });

    test('gives no CORS header to an origin that is not listed', () async {
      for (final origin in [
        'https://evil.test',
        'https://app.example.com.evil.test',
        'http://app.example.com',
        'https://APP.example.com',
        'null',
      ]) {
        final reply = await send(
          _serving(_app),
          'GET',
          '/',
          headers: {'origin': origin},
        );

        expect(reply.body, 'route', reason: origin);
        expect(
          reply.headers.keys.where((name) => name.startsWith('access-control')),
          isEmpty,
          reason: origin,
        );
        expect(reply.headers['vary'], 'Accept, Origin', reason: origin);
      }
    });

    test(
      'answers the preflight of a listed origin without the routes',
      () async {
        final reply = await send(
          _serving(_app),
          'OPTIONS',
          '/todos',
          headers: {
            'origin': _app,
            'access-control-request-method': 'PATCH',
            'access-control-request-headers': 'Content-Type, Idempotency-Key',
          },
        );

        expect(reply.status, 204);
        expect(reply.body, isEmpty);
        expect(reply.headers['access-control-allow-origin'], _app);
        expect(reply.headers['access-control-allow-credentials'], 'true');
        expect(
          reply.headers['access-control-allow-methods'],
          'DELETE, GET, HEAD, PATCH, POST, PUT',
        );
        expect(
          reply.headers['access-control-allow-headers'],
          'content-type, idempotency-key',
        );
        expect(reply.headers['access-control-max-age'], '7200');
        expect(reply.headers['vary'], contains('Origin'));
      },
    );

    test('refuses a preflight from another origin, for another method or '
        'with unreadable headers', () async {
      for (final headers in [
        {'origin': 'https://evil.test', 'access-control-request-method': 'GET'},
        {'origin': _app, 'access-control-request-method': 'TRACE'},
        {
          'origin': _app,
          'access-control-request-method': 'POST',
          'access-control-request-headers': 'bad header',
        },
        {
          'origin': _app,
          'access-control-request-method': 'POST',
          'access-control-request-headers': List.filled(33, 'x-a').join(','),
        },
      ]) {
        final reply = await send(
          _serving(_app),
          'OPTIONS',
          '/',
          headers: headers,
        );

        expect(reply.status, 403, reason: '$headers');
        expect(reply.body, contains('denied'), reason: '$headers');
        expect(
          reply.headers.keys.where((name) => name.startsWith('access-control')),
          isEmpty,
          reason: '$headers',
        );
      }
    });

    test('lets an OPTIONS that is no preflight reach the routes', () async {
      final reply = await send(
        _serving(_app),
        'OPTIONS',
        '/',
        headers: {'origin': _app},
      );

      expect(reply.body, 'route');
    });

    test('adds nothing without CORS_ORIGINS', () async {
      Environment.current = Environment({});
      final handler = const Pipeline()
          .addMiddleware(cors())
          .addHandler((context) => Response(body: 'route'));

      final reply = await send(
        handler,
        'OPTIONS',
        '/',
        headers: {'origin': _app, 'access-control-request-method': 'GET'},
      );

      expect(reply.body, 'route');
      expect(reply.headers['vary'], isNull);
    });

    test('stops at start-up on an entry that is not an origin', () {
      for (final origins in [
        '*',
        'null',
        'https://app.example.com/path',
        'app.example.com',
        'ftp://app.example.com',
        'https://user@app.example.com',
      ]) {
        Environment.current = Environment({'CORS_ORIGINS': origins});

        expect(cors, throwsA(isA<ConfigurationError>()), reason: origins);
      }
    });

    test('compares a listed origin as a browser writes it', () async {
      final reply = await send(
        _serving('HTTPS://App.Example.com:443/'),
        'GET',
        '/',
        headers: {'origin': _app},
      );

      expect(reply.headers['access-control-allow-origin'], _app);
    });
  });
}
