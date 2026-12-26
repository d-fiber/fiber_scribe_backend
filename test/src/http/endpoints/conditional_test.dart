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
import 'package:test/test.dart';

import '../../support/serving.dart';

final class _Count extends Get<void> {
  int value = 1;

  @override
  Result<Map<String, Object?>> call(RequestContext<void> context) => Ok({'count': value});
}

final class _Text extends Get<void> {
  @override
  Result<String> call(RequestContext<void> context) => const Ok('hello');
}

final class _Add extends Post<void> {
  @override
  Result<Map<String, Object?>> call(RequestContext<void> context) => const Ok({'added': true});
}

final class _Signed extends Get<void> {
  @override
  Result<Map<String, Object?>> call(RequestContext<void> context) => const Ok(
    {'signed': true},
    headers: {
      'set-cookie': ['session=a; HttpOnly', 'theme=dark'],
    },
  );
}

final class _Cached extends Get<void> {
  @override
  Result<Map<String, Object?>> call(RequestContext<void> context) => const Ok(
    {'cached': true},
    headers: {
      'cache-control': 'private, max-age=60',
      'vary': ['accept-language', 'authorization'],
      'expires': 'Thu, 01 Jan 2027 00:00:00 GMT',
      'content-location': '/cached',
      'x-request-cost': '3',
    },
  );
}

final class _Versioned extends Get<void> {
  String version = '"v7"';

  @override
  Result<Map<String, Object?>> call(RequestContext<void> context) =>
      Ok({'v': 7}, headers: {'etag': version, 'cache-control': 'no-cache'});
}

void main() {
  test('answers a 304 with the headers of caching the 200 carried, and no other', () async {
    // Arrange
    final handler = Endpoints([_Cached()]).call;
    final first = await send(handler, 'GET', '/');

    // Act
    final held = await send(handler, 'GET', '/', headers: {'if-none-match': first.headers['etag']!});

    // Assert
    expect(held.status, 304);
    expect(held.headers['cache-control'], 'private, max-age=60');
    expect(held.headers['vary'], first.headers['vary']);
    expect(held.headers['expires'], 'Thu, 01 Jan 2027 00:00:00 GMT');
    expect(held.headers['content-location'], '/cached');
    expect(held.headers['x-request-cost'], isNull);
    expect(held.headers['content-type'], isNull);
  });

  test('keeps the ETag of the endpoint and matches it against If-None-Match', () async {
    // Arrange
    final route = _Versioned();
    final handler = Endpoints([route]).call;

    // Act
    final first = await send(handler, 'GET', '/');
    final held = await send(handler, 'GET', '/', headers: {'if-none-match': 'W/"v7"'});
    route.version = '"v8"';
    final changed = await send(handler, 'GET', '/', headers: {'if-none-match': '"v7"'});

    // Assert
    expect(first.headers['etag'], '"v7"');
    expect(held.status, 304);
    expect(held.headers['etag'], '"v7"');
    expect(held.headers['cache-control'], 'no-cache');
    expect(held.headers['content-type'], isNull);
    expect(changed.status, 200);
    expect(changed.headers['etag'], '"v8"');
  });

  test('tags a JSON read, and answers 304 to a client that holds it', () async {
    final route = _Count();
    final handler = Endpoints([route]).call;

    final first = await send(handler, 'GET', '/');
    final tag = first.headers['etag']!;
    final held = await send(
      handler,
      'GET',
      '/',
      headers: {'if-none-match': tag},
    );
    route.value = 2;
    final changed = await send(
      handler,
      'GET',
      '/',
      headers: {'if-none-match': tag},
    );

    expect(tag, matches(RegExp(r'^"[0-9a-f]{64}"$')));
    expect(held.status, 304);
    expect(held.body, '');
    expect(held.headers['etag'], tag);
    expect(changed.status, 200);
    expect(changed.body, '{"count":2}');
    expect(changed.headers['etag'], isNot(tag));
  });

  test('tags neither a text answer nor a write', () async {
    final text = await send(Endpoints([_Text()]).call, 'GET', '/');
    final added = await send(Endpoints([_Add()]).call, 'POST', '/');

    expect(text.headers['etag'], isNull);
    expect(added.headers['etag'], isNull);
  });

  test('keeps each Set-Cookie of a tagged read apart', () async {
    final reply = await send(Endpoints([_Signed()]).call, 'GET', '/');

    expect(reply.headers['etag'], isNotNull);
    expect(reply.cookies, ['session=a; HttpOnly', 'theme=dark']);
  });

  test('sends no Content-Type with a 304 a route answers itself', () async {
    // Arrange
    final handler = Endpoints([_Unchanged()]).call;

    // Act
    final reply = await send(handler, 'GET', '/');

    // Assert
    expect(reply.status, 304);
    expect(reply.headers['content-type'], isNull);
  });
}

final class _Unchanged extends Get<void> {
  @override
  Result<Object?> call(RequestContext<void> context) => Response(statusCode: 304);
}
