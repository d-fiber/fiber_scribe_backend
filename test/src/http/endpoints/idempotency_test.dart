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
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:engine/services.dart' show IdempotencyKeys;
import 'package:scribe/scribe.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../support/clients.dart';
import '../../support/serving.dart';

final class _Orders extends Post<String> {
  int runs = 0;

  Completer<void>? hold;

  @override
  Future<Result<String>> call(RequestContext<String> context) async {
    runs++;
    await hold?.future;
    if (context.body == 'break') throw StateError('down');
    return Ok('order $runs of ${context.body}', status: 201);
  }
}

final class _Uploads extends Post<void> {
  int runs = 0;

  @override
  Future<Result<String>> call(RequestContext<void> context) async {
    runs++;
    final bytes = await context.request.bytes().fold<int>(
      0,
      (count, chunk) => count + chunk.length,
    );
    return Ok('upload $runs of $bytes bytes', status: 201);
  }
}

final class _SignIn extends Post<void> {
  @override
  Result<String> call(RequestContext<void> context) => const Ok(
    'signed in',
    headers: {
      'set-cookie': ['session=a; HttpOnly', 'theme=dark'],
      'link': ['</a>; rel=next', '</b>; rel=prev'],
    },
  );
}

final class _Refresh extends Post<void> {
  int runs = 0;

  @override
  Result<String> call(RequestContext<void> context) {
    runs++;
    return Ok(
      'tokens $runs',
      headers: const {'cache-control': 'private, No-Store'},
    );
  }
}

final class _Feed extends Post<void> {
  _Feed(this.rest);

  final Completer<void> rest;

  int runs = 0;

  @override
  Result<String> call(RequestContext<void> context) {
    runs++;
    final events = StreamController<List<int>>()..add('first'.codeUnits);
    rest.future.then((_) => events.close());
    return Response.stream(body: events.stream);
  }
}

String _withPrefix(String prefix) {
  final url = Uri.parse(
    Platform.environment['VALKEY_TEST_URL'] ??
        (throw StateError('VALKEY_TEST_URL is not set')),
  );
  return '${url.replace(queryParameters: {...url.queryParameters, 'prefix': prefix})}';
}

Future<void> _openUnprefixed() => Valkey.open(
  Platform.environment['VALKEY_TEST_URL'] ??
      (throw StateError('VALKEY_TEST_URL is not set')),
);

String _newKey() =>
    'key-${Random().nextInt(1 << 32)}-${DateTime.now().microsecondsSinceEpoch}';

String _keyOf(String presented) => IdempotencyKeys(Valkey.client).keyOf(
  prefix: Valkey.client.url.prefix,
  account: null,
  address: '127.0.0.1',
  method: 'POST',
  target: '/?',
  presented: presented,
);

Handler _serving(_Orders route) => const Pipeline()
    .addMiddleware(requestScope())
    .addHandler(Endpoints([route]).call);

Future<Reply> _post(_Orders route, String body, {String? key}) => send(
  _serving(route),
  'POST',
  '/',
  headers: {
    'content-type': 'text/plain; charset=utf-8',
    'idempotency-key': ?key,
  },
  body: body,
);

void main() {
  setUpAll(() async {
    await Valkey.open(
      Platform.environment['VALKEY_TEST_URL'] ??
          (throw StateError('VALKEY_TEST_URL is not set')),
    );
  });

  tearDownAll(Valkey.close);

  test('runs a write once per key, and replays its answer', () async {
    final route = _Orders();
    final key = _newKey();

    final first = await _post(route, 'milk', key: key);
    final again = await _post(route, 'milk', key: key);

    expect(route.runs, 1);
    expect((first.status, first.body), (201, 'order 1 of milk'));
    expect((again.status, again.body), (201, 'order 1 of milk'));
    expect(again.headers['idempotent-replayed'], 'true');
    expect(first.headers['idempotent-replayed'], isNull);
  });

  test('refuses a key sent again with another body', () async {
    final route = _Orders();
    final key = _newKey();
    await _post(route, 'milk', key: key);

    final other = await _post(route, 'bread', key: key);

    expect(other.status, 409);
    expect(other.body, contains('another body'));
    expect(route.runs, 1);
  });

  test('tells two bodies apart whatever their type, and still hands the '
      'route its bytes', () async {
    final route = _Uploads();
    final key = _newKey();
    Future<Reply> upload(String body) => send(
      const Pipeline()
          .addMiddleware(requestScope())
          .addHandler(Endpoints([route]).call),
      'POST',
      '/',
      headers: {
        'content-type': 'application/octet-stream',
        'idempotency-key': key,
      },
      body: body,
    );

    final first = await upload('abc');
    final other = await upload('abcd');
    final again = await upload('abc');

    expect((first.status, first.body), (201, 'upload 1 of 3 bytes'));
    expect(other.status, 409);
    expect(other.body, contains('another body'));
    expect((again.status, again.body), (201, 'upload 1 of 3 bytes'));
    expect(route.runs, 1);
  });

  test('keeps the answers of two prefixes on one database apart', () async {
    final route = _Orders();
    final key = _newKey();
    addTearDown(_openUnprefixed);

    await Valkey.open(_withPrefix('staging-'));
    final staging = await _post(route, 'milk', key: key);
    final stored = await Valkey.client.command([
      'KEYS',
      'staging-scribe:idempotency:*',
    ]);
    await Valkey.open(_withPrefix('production-'));
    final production = await _post(route, 'bread', key: key);

    expect((staging.status, staging.body), (201, 'order 1 of milk'));
    expect(
      (production.status, production.body),
      (201, 'order 2 of bread'),
      reason: 'production read the answer staging kept',
    );
    expect(stored, isNotEmpty, reason: 'the answer of staging has no prefix');
  });

  test('refuses a second send while the first runs', () async {
    final route = _Orders()..hold = Completer();
    final key = _newKey();

    final first = _post(route, 'milk', key: key);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final second = await _post(route, 'milk', key: key);
    route.hold!.complete();

    expect(second.status, 409);
    expect(second.body, contains('being handled'));
    expect((await first).status, 201);
  });

  test('forgets an answer of 500, so the next send runs', () async {
    final route = _Orders();
    final key = _newKey();

    expect((await _post(route, 'break', key: key)).status, 500);
    expect((await _post(route, 'break', key: key)).status, 500);

    expect(route.runs, 2);
  });

  test('runs every send without a key, and refuses a key too long', () async {
    final route = _Orders();

    await _post(route, 'milk');
    await _post(route, 'milk');
    final long = await _post(route, 'milk', key: 'k' * 256);

    expect(route.runs, 2);
    expect(long.status, 400);
  });

  test('keeps each Set-Cookie of the first answer apart, and replays the '
      'other repeated headers', () async {
    final key = _newKey();
    Future<Reply> signIn() => send(
      const Pipeline()
          .addMiddleware(requestScope())
          .addHandler(Endpoints([_SignIn()]).call),
      'POST',
      '/',
      headers: {'idempotency-key': key},
    );

    final first = await signIn();
    final again = await signIn();

    expect(first.cookies, ['session=a; HttpOnly', 'theme=dark']);
    expect(again.headers['idempotent-replayed'], 'true');
    expect(again.cookies, isEmpty);
    expect(again.headers['link'], '</a>; rel=next,</b>; rel=prev');
  });

  test('sends a streamed answer as it comes, without gathering it, and runs '
      'it again for the next send', () async {
    final rest = Completer<void>();
    final route = _Feed(rest);
    final key = _newKey();
    final server = await serve(
      const Pipeline()
          .addMiddleware(requestScope())
          .addHandler(Endpoints([route]).call),
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(() => server.close(force: true));
    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    final request = await client.post('127.0.0.1', server.port, '/');
    request.headers.set('idempotency-key', key);
    final response = await request.close().timeout(const Duration(seconds: 5));
    final chunks = StreamIterator(response);
    final first = await chunks.moveNext().timeout(const Duration(seconds: 5));
    final chunk = String.fromCharCodes(chunks.current);
    rest.complete();
    await chunks.cancel();
    final again = await send(
      const Pipeline()
          .addMiddleware(requestScope())
          .addHandler(Endpoints([route]).call),
      'POST',
      '/',
      headers: {'idempotency-key': key},
    );

    expect(first, isTrue);
    expect(chunk, 'first');
    expect(again.headers['idempotent-replayed'], isNull);
    expect(route.runs, 2);
  });

  test('neither keeps nor replays an answer marked no-store', () async {
    final route = _Refresh();
    final key = _newKey();
    Future<Reply> refresh() => send(
      const Pipeline()
          .addMiddleware(requestScope())
          .addHandler(Endpoints([route]).call),
      'POST',
      '/',
      headers: {'idempotency-key': key},
    );

    final first = await refresh();
    final again = await refresh();
    final kept = await Valkey.client.command([
      'EXISTS',
      _keyOf(key),
    ]);

    expect((first.body, again.body), ('tokens 1', 'tokens 2'));
    expect(again.headers['idempotent-replayed'], isNull);
    expect(route.runs, 2);
    expect(kept, 0, reason: 'a credential stays in Valkey after its answer');
  });

  test('runs a write again instead of replaying an entry kept with '
      'no-store', () async {
    final route = _Refresh();
    final presented = _newKey();
    final keys = IdempotencyKeys(Valkey.client);
    final key = _keyOf(presented);
    final fingerprint = '${sha256.convert(const [])}';
    await keys.take(key, fingerprint);
    await keys.settle(
      key,
      fingerprint,
      status: 200,
      headers: [('Cache-Control', 'no-store')],
      answer: utf8.encode('tokens of a rotated refresh token'),
    );

    final reply = await send(
      const Pipeline()
          .addMiddleware(requestScope())
          .addHandler(Endpoints([route]).call),
      'POST',
      '/',
      headers: {'idempotency-key': presented},
    );

    expect(reply.body, 'tokens 1');
    expect(reply.headers['idempotent-replayed'], isNull);
    expect(route.runs, 1);
  });

  test('runs and replays a write of a TestRequestContext', () async {
    final route = _Orders();
    final key = _newKey();
    Future<Response> order() => Endpoints([route]).call(
      TestRequestContext(
        path: '/',
        method: HttpMethod.post,
        headers: {
          'content-type': 'text/plain; charset=utf-8',
          'idempotency-key': key,
        },
        body: 'milk',
      ).context,
    );

    final first = await order();
    final again = await order();

    expect(first.statusCode, 201);
    expect(again.headers['idempotent-replayed'], 'true');
    expect(await again.body(), 'order 1 of milk');
    expect(route.runs, 1);
  });
}
