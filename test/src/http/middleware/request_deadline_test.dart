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

import 'package:scribe/scribe.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../support/serving.dart';

const _short = Duration(milliseconds: 50);

Handler _answeringAfter(Duration delay) {
  return (context) async {
    await Future<void>.delayed(delay);
    return Response(body: 'done');
  };
}

final class _Slow extends Get<void> {
  _Slow(this.delay, this.deadline, {Duration? bodyTimeout})
    : _bodyTimeout = bodyTimeout ?? Request.defaultBodyTimeout;

  final Duration delay;

  @override
  final Duration? deadline;

  final Duration _bodyTimeout;

  @override
  Duration get bodyTimeout => _bodyTimeout;

  @override
  Future<Result<String>> call(RequestContext<void> context) async {
    await Future<void>.delayed(delay);
    return const Ok('done');
  }
}

void main() {
  group('requestDeadline', () {
    setUp(() => Logger.configure(sink: LogRecorder().call));
    tearDown(Logger.reset);

    test(
      'answers 503 to a route that takes longer than its deadline',
      () async {
        final watch = Stopwatch()..start();
        final reply = await send(
          _answeringAfter(const Duration(seconds: 2)).use(
            requestDeadline(after: _short),
          ),
          'GET',
          '/slow',
        );

        expect(reply.status, 503);
        expect(
          (jsonDecode(reply.body) as Map<String, Object?>)['error'],
          containsPair('kind', 'unavailable'),
        );
        expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
      },
    );

    test('hands on the answer of a route within its deadline', () async {
      final reply = await send(
        _answeringAfter(Duration.zero).use(requestDeadline()),
        'GET',
        '/',
      );

      expect((reply.status, reply.body), (200, 'done'));
    });

    test('lets a folder give its routes a longer deadline', () async {
      final handler = const Pipeline()
          .addMiddleware(requestDeadline(after: _short))
          .addMiddleware(requestDeadline(after: const Duration(seconds: 5)))
          .addHandler(_answeringAfter(const Duration(milliseconds: 200)));

      final reply = await send(handler, 'GET', '/');

      expect((reply.status, reply.body), (200, 'done'));
    });

    test('lets a folder give its routes a shorter deadline', () async {
      final handler = const Pipeline()
          .addMiddleware(requestDeadline(after: const Duration(seconds: 5)))
          .addMiddleware(requestDeadline(after: _short))
          .addHandler(_answeringAfter(const Duration(seconds: 2)));

      expect((await send(handler, 'GET', '/')).status, 503);
    });

    test('gives a route the deadline it sets, shorter or longer', () async {
      final quick = Endpoints([_Slow(const Duration(seconds: 2), _short)]);
      final patient = Endpoints([
        _Slow(const Duration(milliseconds: 200), const Duration(seconds: 5)),
      ]);

      final cut = await send(
        quick.call.use(requestDeadline(after: const Duration(seconds: 5))),
        'GET',
        '/',
      );
      final served = await send(
        patient.call.use(requestDeadline(after: _short)),
        'GET',
        '/',
      );

      expect(cut.status, 503);
      expect(served.status, 200);
    });

    test('gives a route that sets no deadline at least its body timeout, '
        'and keeps a longer one', () async {
      final upload = Endpoints([
        _Slow(
          const Duration(milliseconds: 200),
          null,
          bodyTimeout: const Duration(seconds: 5),
        ),
      ]);
      final plain = Endpoints([
        _Slow(const Duration(milliseconds: 200), null, bodyTimeout: _short),
      ]);

      final uploaded = await send(
        upload.call.use(requestDeadline(after: _short)),
        'GET',
        '/',
      );
      final kept = await send(
        plain.call.use(requestDeadline(after: const Duration(seconds: 5))),
        'GET',
        '/',
      );

      expect(uploaded.status, 200);
      expect(kept.status, 200);
    });

    test('refuses a route whose deadline is not positive', () {
      expect(
        () => Endpoints([_Slow(Duration.zero, Duration.zero)]),
        throwsArgumentError,
      );
    });

    test('cancels the body of a response that comes too late', () async {
      final cancelled = Completer<void>();
      final body = StreamController<List<int>>(onCancel: cancelled.complete);
      final handler = requestDeadline(after: _short)((context) async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        return Response.stream(body: body.stream);
      });

      expect((await send(handler, 'GET', '/')).status, 503);
      await cancelled.future.timeout(const Duration(seconds: 2));
    });

    test('logs the request that passed its deadline, and a failure that '
        'comes after it', () async {
      final log = LogRecorder();
      Logger.configure(sink: log.call, format: LogFormat.json);
      addTearDown(Logger.reset);
      final failed = Completer<void>();
      final handler = requestDeadline(after: _short)((context) async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        scheduleMicrotask(failed.complete);
        throw StateError('password=hunter2');
      });

      expect((await send(handler, 'GET', '/late?token=abc')).status, 503);
      await failed.future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(Duration.zero);

      expect(log.entries.map((entry) => entry['message']), [
        'a request passed its deadline, answered 503',
        'a handler failed after its deadline',
      ]);
      expect(log.entries.map((entry) => entry['path']), ['/late', '/late']);
      expect(log.lines.join(), isNot(contains('hunter2')));
    });

    test('logs each late request with its own request id', () async {
      final log = LogRecorder();
      Logger.configure(sink: log.call, format: LogFormat.json);
      final handler = const Pipeline()
          .addMiddleware(requestScope())
          .addMiddleware(requestDeadline(after: _short))
          .addHandler(_answeringAfter(const Duration(seconds: 1)));

      final replies = await Future.wait([
        send(handler, 'GET', '/first'),
        Future<void>.delayed(
          const Duration(milliseconds: 20),
        ).then((_) => send(handler, 'GET', '/second')),
      ]);

      expect(replies.map((reply) => reply.status), [503, 503]);
      expect(
        {
          for (final entry in log.entries) entry['path']: entry['request_id'],
        },
        {
          '/first': replies.first.headers['x-request-id'],
          '/second': replies.last.headers['x-request-id'],
        },
      );
    });

    test('passes on a failure that comes before the deadline', () async {
      final handler = requestDeadline()((context) => throw StateError('no'));

      expect((await send(handler, 'GET', '/')).status, 500);
    });

    test('refuses a deadline that is not positive', () {
      expect(
        () => requestDeadline(after: Duration.zero),
        throwsArgumentError,
      );
    });
  });
}
