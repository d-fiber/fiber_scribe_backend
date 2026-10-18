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

import '../../support/engine_mode.dart';
import '../../support/serving.dart';

Handler _serving({Map<String, Object> headers = const {}}) {
  return const Pipeline()
      .addMiddleware(securityHeaders())
      .addHandler((context) => Response(body: '{}', headers: headers));
}

void main() {
  group('securityHeaders', () {
    test(
      'adds the headers that keep a browser from misusing an answer',
      () async {
        final reply = await send(_serving(), 'GET', '/');

        expect(reply.headers['x-content-type-options'], 'nosniff');
        expect(reply.headers['referrer-policy'], 'no-referrer');
        expect(reply.headers['x-frame-options'], 'DENY');
        expect(
          reply.headers['content-security-policy'],
          defaultContentSecurityPolicy,
        );
        expect(reply.headers['strict-transport-security'], isNull);
      },
    );

    test('keeps a header the answer sets itself', () async {
      final reply = await send(
        _serving(
          headers: {
            'Content-Security-Policy': "default-src 'self'",
            'Referrer-Policy': 'strict-origin',
          },
        ),
        'GET',
        '/',
      );

      expect(reply.headers['content-security-policy'], "default-src 'self'");
      expect(reply.headers['referrer-policy'], 'strict-origin');
      expect(reply.headers['x-frame-options'], 'DENY');
    });

    test(
      'keeps a browser on HTTPS when a proxy saw HTTPS',
      () async {
        Future<Reply> forwarded(String protocol) => send(
          _serving(),
          'GET',
          '/',
          headers: {'x-forwarded-proto': protocol},
        );

        expect(
          (await forwarded('https')).headers['strict-transport-security'],
          'max-age=31536000',
        );
        expect(
          (await forwarded('http')).headers['strict-transport-security'],
          isNull,
        );
      },
      skip: shelfOnly(
        'the engine reads X-Forwarded-Proto only behind TRUSTED_PROXY_HOPS',
      ),
    );
  });
}
