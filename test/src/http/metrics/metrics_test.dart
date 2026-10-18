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

import 'package:scribe/scribe.dart';
import 'package:scribe/src/http/metrics/metrics_endpoint.dart';
import 'package:scribe/src/http/metrics/request_metrics.dart';
import 'package:test/test.dart';

import '../../support/engine_mode.dart';
import '../../support/serving.dart';

void main() {
  const token = 'a-metrics-token-of-thirty-two-chars';

  setUp(Metrics.reset);

  tearDown(() => Environment.current = Environment(const {}));

  Handler measured(Handler handler) =>
      const Pipeline().addMiddleware(requestMetrics()).addHandler(handler);

  Map<String, List<double>> seriesOf(String name) => Metrics.snapshot().families
      .firstWhere((family) => family.name == name)
      .series;

  group('requestMetrics', () {
    test('counts each request by method, route and status class', () async {
      final router = Router()
        ..post('/todos', (RequestContext context) => Response(statusCode: 201))
        ..get('/todos/<id>', (RequestContext context) => Response());
      final handler = measured(router.call);

      await send(handler, 'POST', '/todos');
      await send(handler, 'GET', '/todos/0192f3a4-7c1e-7d2a-9b1f-3c2d1e0f4a5b');
      await send(handler, 'GET', '/todos/42');

      expect(seriesOf('scribe_http_requests_total'), {
        '{method="POST",route="/todos",status="2xx"}': [1],
        '{method="GET",route="/todos/<id>",status="2xx"}': [2],
      });
      expect(
        seriesOf('scribe_http_request_duration_seconds').keys,
        [
          '{method="POST",route="/todos"}',
          '{method="GET",route="/todos/<id>"}',
        ],
      );
      expect(seriesOf('scribe_http_requests_in_flight'), {
        '': [0],
      });
    });

    test(
      'counts a 404 as unmatched and a handler that throws as 5xx',
      () async {
        final missing = measured((context) => Response(statusCode: 404));
        final failing = measured((context) => throw StateError('boom'));

        await send(missing, 'GET', '/wp-admin/setup.php');
        await send(failing, 'DELETE', '/todos');

        expect(seriesOf('scribe_http_requests_total'), {
          '{method="GET",route="unmatched",status="4xx"}': [1],
          '{method="DELETE",route="unmatched",status="5xx"}': [1],
        });
      },
    );

    test('labels unmatched every answer given before any router matched, '
        'whatever its path and status', () async {
      final handler = measured(
        (context) => Response(
          statusCode: int.parse(context.request.uri.pathSegments.first),
        ),
      );

      for (final path in ['/401/a', '/403/b', '/429/c', '/200/d', '/200/e']) {
        await send(handler, 'GET', path);
      }

      expect(seriesOf('scribe_http_requests_total'), {
        '{method="GET",route="unmatched",status="4xx"}': [3],
        '{method="GET",route="unmatched",status="2xx"}': [2],
      });
    });

    test('labels a request routed by a router with the pattern it matched, '
        'mount prefixes included', () async {
      final todos = Router()
        ..get('/todos/<id>', (RequestContext context) => Response());
      final api = Router()
        ..mount('/v1', todos.call)
        ..get('/v1/<page>', (RequestContext context) => Response());
      final handler = measured(api.call);

      await send(handler, 'GET', '/v1/todos/42');
      await send(handler, 'GET', '/v1/todos/43');
      await send(handler, 'GET', '/v1/about');
      await send(handler, 'GET', '/v2/todos/42');

      expect(seriesOf('scribe_http_requests_total'), {
        '{method="GET",route="/v1/todos/<id>",status="2xx"}': [2],
        '{method="GET",route="/v1/<page>",status="2xx"}': [1],
        '{method="GET",route="unmatched",status="4xx"}': [1],
      });
    });

    test(
      'labels a method outside the known ones as other',
      () async {
        await send(measured((context) => Response()), 'TRACE', '/');

        expect(
          seriesOf('scribe_http_requests_total').keys.single,
          '{method="other",route="unmatched",status="2xx"}',
        );
      },
      skip: shelfOnly(
        'the engine answers 405 to a method it does not know, and counts it itself',
      ),
    );

    test('names at most its most routes, then other', () async {
      final router = Router();
      for (var index = 0; index <= maxRouteLabels; index++) {
        router.get('/r$index', (RequestContext context) => Response());
      }
      final handler = measured(router.call);

      for (var index = 0; index <= maxRouteLabels; index++) {
        await send(handler, 'GET', '/r$index');
      }

      final routes = seriesOf('scribe_http_requests_total').keys;
      expect(routes, hasLength(maxRouteLabels + 1));
      expect(routes.last, '{method="GET",route="other",status="2xx"}');
    });
  });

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
