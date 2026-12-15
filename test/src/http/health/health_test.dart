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
import 'package:fiber_scribe_backend/src/http/health/health.dart';
import 'package:fiber_scribe_backend/src/http/health/health_check.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../support/clients.dart';
import '../../support/serving.dart';

void main() {
  Response project(RequestContext context) => Response(body: 'project');

  HealthCheck passing(List<String> calls) => HealthCheck('passing', () async => calls.add('passing'));

  final failing = HealthCheck(
    'database',
    () async => throw StateError('postgres://app:hunter2@10.0.0.7/app down'),
  );

  late LogRecorder log;

  setUp(() {
    log = LogRecorder();
    Logger.configure(sink: log.call, format: LogFormat.json);
  });

  tearDown(Logger.reset);

  test('answers the liveness probe without running any check', () async {
    final calls = <String>[];
    final handler = withHealth(project, checks: [passing(calls)]);

    final reply = await send(handler, 'GET', '/_health/live');

    expect(reply.status, 200);
    expect(jsonDecode(reply.body), {'status': 'live'});
    expect(reply.headers['cache-control'], 'no-store');
    expect(calls, isEmpty);
  });

  test('leaves every other path to the project', () async {
    final handler = withHealth(project, checks: const []);

    expect((await send(handler, 'GET', '/todos')).body, 'project');
    expect((await send(handler, 'GET', '/_healthy')).body, 'project');
  });

  test('answers 404 under its path and 405 to another method', () async {
    final handler = withHealth(project, checks: const []);

    expect((await send(handler, 'GET', '/_health')).status, 404);
    expect((await send(handler, 'GET', '/_health/other')).status, 404);
    expect((await send(handler, 'POST', '/_health/ready')).status, 405);
    expect((await send(handler, 'TRACE', '/_health/live')).status, 405);
    expect((await send(handler, 'HEAD', '/_health/ready')).status, 200);
  });

  test('answers ready when every check passes', () async {
    final handler = withHealth(project, checks: [passing([])]);

    final reply = await send(handler, 'GET', '/_health/ready');

    expect(reply.status, 200);
    expect(jsonDecode(reply.body), {'status': 'ready'});
    expect(log.lines, isEmpty);
  });

  test(
    'answers 503 with nothing of the failure, and logs it masked once',
    () async {
      final handler = withHealth(project, checks: [passing([]), failing]);

      final reply = await send(handler, 'GET', '/_health/ready');
      await Future<void>.delayed(readinessKept);
      await send(handler, 'GET', '/_health/ready');

      expect(reply.status, 503);
      expect(jsonDecode(reply.body), {'status': 'unavailable'});
      final entry = log.entries.single;
      expect(entry['severity'], 'WARNING');
      expect(entry['message'], 'not ready');
      expect(entry['database'], contains('10.0.0.7'));
      expect(entry.keys, isNot(contains('passing')));
      expect(log.lines.single, isNot(contains('hunter2')));
    },
  );

  test(
    'answers 503 when a check does not answer within the deadline',
    () async {
      final hanging = HealthCheck('valkey', () => Completer<void>().future);
      final handler = withHealth(project, checks: [hanging]);

      final reply = await send(handler, 'GET', '/_health/ready');

      expect(reply.status, 503);
      expect(log.entries.single['valkey'], contains('no answer'));
    },
  );

  test('logs when the server is ready again', () async {
    var down = true;
    final flapping = HealthCheck('database', () async {
      if (down) throw StateError('down');
    });
    final handler = withHealth(project, checks: [flapping]);

    await send(handler, 'GET', '/_health/ready');
    down = false;
    await Future<void>.delayed(readinessKept);
    final reply = await send(handler, 'GET', '/_health/ready');

    expect(reply.status, 200);
    expect(log.entries.map((entry) => entry['message']), [
      'not ready',
      'ready again',
    ]);
  });

  test('runs the checks once for probes that arrive together or within '
      'a second', () async {
    final calls = <String>[];
    final slow = HealthCheck('slow', () async {
      calls.add('slow');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    final handler = withHealth(project, checks: [slow]);

    final replies = await Future.wait([
      for (var index = 0; index < 5; index++) send(handler, 'GET', '/_health/ready'),
    ]);
    await send(handler, 'GET', '/_health/ready');

    expect(replies.map((reply) => reply.status), everyElement(200));
    expect(calls, hasLength(1));
  });

  group('the checks of a scribe server', () {
    tearDown(() async {
      await Valkey.close();
      await TestDatabase.close();
    });

    test('fail before the services open', () async {
      final reply = await send(withHealth(project), 'GET', '/_health/ready');

      expect(reply.status, 503);
      expect(log.entries.single.keys, containsAll(['database', 'valkey']));
    });

    test('pass once Postgres and Valkey answer', () async {
      await TestDatabase.open();
      await Valkey.open(Platform.environment['VALKEY_TEST_URL'] ?? '');

      final reply = await send(withHealth(project), 'GET', '/_health/ready');

      expect(reply.status, 200, reason: log.lines.join('\n'));
    });
  });
}
