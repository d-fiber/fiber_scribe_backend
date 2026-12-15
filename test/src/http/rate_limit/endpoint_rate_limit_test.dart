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

import 'dart:convert';
import 'dart:io';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:test/test.dart';

import '../../support/clients.dart';
import '../../support/serving.dart';
import 'same_name/first.dart' as first;
import 'same_name/second.dart' as second;

final class _Default extends Get<void> {
  @override
  Result<String> call(RequestContext<void> context) => const Ok('ok');
}

final class _Tight extends Get<void> {
  _Tight(this.key);

  final String key;

  @override
  RateLimit get rateLimit => RateLimit(key: key, limit: 2, window: const Duration(minutes: 1));

  @override
  Result<String> call(RequestContext<void> context) => const Ok('ok');
}

final class _Open extends Get<void> {
  @override
  RateLimit? get rateLimit => null;

  @override
  Result<String> call(RequestContext<void> context) => const Ok('ok');
}

Handler _serving(Endpoint<Object?> endpoint, {String? account}) {
  final router = RouteTable([
    ScribeRoute('/r', Endpoints([endpoint])),
  ]);
  return const Pipeline()
      .addMiddleware(requestScope())
      .addMiddleware(
        (handler) => (context) {
          if (account != null) {
            RequestScope.current!.identify(
              AuthenticatedCaller(id: account, role: 'member'),
            );
          }
          return handler(context);
        },
      )
      .addHandler(router.call);
}

Future<List<int>> _statuses(Handler handler, int calls) async => [
  for (var i = 0; i < calls; i++) (await send(handler, 'GET', '/r')).status,
];

void main() {
  tearDown(() {
    RateLimiter.port = null;
    RateLimiter.peekPort = null;
  });

  test('limits every route to 300 calls a minute by default', () {
    final limit = _Default().rateLimit!;

    expect(limit.key, '_Default');
    expect(limit.limit, 300);
    expect(limit.window, const Duration(minutes: 1));
    expect(limit.maxPenalty, const Duration(minutes: 15));
  });

  test('counts two routes of the same class name apart', () async {
    final limiter = RateLimiter.useMemory();
    final router = RouteTable([
      ScribeRoute('/first', Endpoints([first.Live()])),
      ScribeRoute('/second', Endpoints([second.Live()])),
    ]);
    final handler = const Pipeline().addMiddleware(requestScope()).addHandler(router.call);

    await send(handler, 'GET', '/first');
    await send(handler, 'GET', '/second');
    final keys = [first.Live().rateLimit!.key, second.Live().rateLimit!.key];

    expect(keys.toSet(), hasLength(2));
    expect(keys, everyElement(startsWith('Live')));
    expect(
      limiter.counts.keys.where((key) => key.startsWith('Live')),
      hasLength(2),
    );
    expect(first.Live().rateLimit!.key, keys.first);
  });

  test('answers 429 with Retry-After past the limit of a route', () async {
    RateLimiter.useMemory();
    final handler = _serving(_Tight('tight'));

    expect(await _statuses(handler, 2), [200, 200]);
    final refused = await send(handler, 'GET', '/r');

    expect(refused.status, 429);
    expect(refused.headers['retry-after'], '60');
    expect(
      (jsonDecode(refused.body) as Map<String, Object?>)['error'],
      containsPair('kind', 'tooManyRequests'),
    );
  });

  test('never limits a route whose limit is null', () async {
    final limiter = RateLimiter.useMemory();

    expect(await _statuses(_serving(_Open()), 5), everyElement(200));
    expect(limiter.counts, isEmpty);
  });

  test('counts each account apart, and others on their address', () async {
    final limiter = RateLimiter.useMemory();
    final route = _Tight('accounts');

    await _statuses(_serving(route, account: 'ana'), 1);
    await _statuses(_serving(route, account: 'bob'), 1);
    await _statuses(_serving(route), 1);

    expect(limiter.counts, {
      'accounts:account:ana': 1,
      'accounts:account:bob': 1,
      'accounts:ip:127.0.0.1': 1,
    });
  });

  test('counts in Valkey across instances once opened', () async {
    await Valkey.open(
      Platform.environment['VALKEY_TEST_URL'] ?? (throw StateError('VALKEY_TEST_URL is not set')),
    );
    addTearDown(Valkey.close);
    RateLimiter.open();
    final key = 'scribe-test:${Identifier.next()}';

    expect(await _statuses(_serving(_Tight(key)), 3), [200, 200, 429]);
    expect(await _statuses(_serving(_Tight(key)), 1), [429]);
  });
}
