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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/http/metrics/metrics_endpoint.dart';
import 'package:test/test.dart';

import '../../support/serving.dart';

void main() {
  const token = 'a-metrics-token-of-thirty-two-chars';

  setUp(Metrics.reset);

  tearDown(() => Environment.current = Environment(const {}));

  group('withMetrics', () {
    Future<Reply> scrape(String? bearer, {String method = 'GET'}) {
      final handler = withMetrics((context) => Response(body: 'project'));
      return send(
        handler,
        method,
        '/_metrics',
        headers: {if (bearer != null) 'authorization': 'Bearer $bearer'},
      );
    }

    test('answers the metrics to the bearer of METRICS_TOKEN', () async {
      Environment.current = Environment({'METRICS_TOKEN': token});
      Metrics.counter('app_total', help: 'A.').add();

      final reply = await scrape(token);

      expect(reply.status, 200);
      expect(reply.headers['content-type'], 'text/plain; version=0.0.4');
      expect(reply.body, contains('app_total 1\n'));
    });

    test('answers 404 without the token, with another, or with another '
        'method', () async {
      Environment.current = Environment({'METRICS_TOKEN': token});

      expect((await scrape(null)).status, 404);
      expect((await scrape('${token}x')).status, 404);
      expect((await scrape(token.substring(1))).status, 404);
      expect((await scrape(token, method: 'POST')).status, 404);
    });

    test('answers 404 to everyone without METRICS_TOKEN', () async {
      expect((await scrape(token)).status, 404);
    });

    test('leaves every other path to the project', () async {
      final handler = withMetrics((context) => Response(body: 'project'));

      expect((await send(handler, 'GET', '/_metricsx')).body, 'project');
    });

    test('refuses a METRICS_TOKEN shorter than 32 characters', () {
      Environment.current = Environment({'METRICS_TOKEN': 'short'});

      expect(
        () => withMetrics((context) => Response()),
        throwsA(isA<ConfigurationError>()),
      );
    });
  });
}
