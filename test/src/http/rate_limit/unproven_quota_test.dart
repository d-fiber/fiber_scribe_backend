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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/clients/valkey/connection/valkey_client.dart';
import 'package:fiber_scribe_backend/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_scribe_backend/src/http/rate_limit/drivers/valkey_rate_limiter.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../support/serving.dart';

final class _Job extends Internal<void> {
  @override
  Result call(RequestContext<void> context) => const Ok('done');
}

final class _Open extends Get<void> {
  @override
  AllowedCaller get caller => AllowedCaller.anonymous;

  @override
  Result call(RequestContext<void> context) => const Ok('open');
}

final class _Me extends Get<void> {
  @override
  AllowedCaller get caller => AllowedCaller.authenticated;

  @override
  Result call(RequestContext<void> context) => const Ok('me');
}

Handler _serving() {
  final router = RouteTable([
    ScribeRoute('/job', Endpoints([_Job()])),
    ScribeRoute('/open', Endpoints([_Open()])),
  ]);
  return const Pipeline().addMiddleware(requestScope()).addHandler(router.call);
}

Handler _guarded() {
  final router = RouteTable([
    ScribeRoute('/me', Endpoints([_Me()])),
  ]);
  return const Pipeline()
      .addMiddleware(requestScope())
      .addMiddleware(
        bearerAuthentication<AuthenticatedCaller>(
          authenticator: (context, token) async =>
              token == 'good' ? const AuthenticatedCaller(id: 'ana', role: 'member') : null,
        ),
      )
      .addHandler(router.call);
}

Handler _basicGuarded(Future<void> held, void Function() checked) {
  final router = RouteTable([
    ScribeRoute('/me', Endpoints([_Me()])),
  ]);
  return const Pipeline()
      .addMiddleware(requestScope())
      .addMiddleware(
        basicAuthentication<AuthenticatedCaller>(
          authenticator: (context, username, password) async {
            checked();
            await held;
            return password == 'right' ? const AuthenticatedCaller(id: 'ana', role: 'member') : null;
          },
        ),
      )
      .addHandler(router.call);
}

String _basicOf(String password) => 'Basic ${base64Encode(utf8.encode('ana:$password'))}';

Future<List<int>> _statuses(
  Handler handler,
  String method,
  String path,
  int calls, {
  Map<String, String> headers = const {},
}) async => [
  for (var i = 0; i < calls; i++) (await send(handler, method, path, headers: headers)).status,
];

void main() {
  late MemoryRateLimiter limiter;

  setUpAll(() {
    Environment.current = Environment({'INTERNAL_SECRET': 's3cret'});
  });
  setUp(() => limiter = RateLimiter.useMemory());
  tearDown(() {
    RateLimiter.port = null;
    RateLimiter.peekPort = null;
  });

  test(
    'blocks an address after twenty wrong secrets, the right one too',
    () async {
      final wrong = await _statuses(
        _serving(),
        'POST',
        '/job',
        20,
        headers: {'x-internal-secret': 'guess'},
      );
      final blocked = await send(
        _serving(),
        'POST',
        '/job',
        headers: {'x-internal-secret': 's3cret'},
      );

      expect(wrong, everyElement(401));
      expect(blocked.status, 429);
      expect(blocked.headers['retry-after'], '60');
      expect(blocked.body, contains('"kind":"tooManyRequests"'));
    },
  );

  test('checks at most twenty passwords of one address sent at once', () async {
    final held = Completer<void>();
    var checked = 0;
    final handler = _basicGuarded(held.future, () => checked++);

    final calls = [
      for (var i = 0; i < 30; i++) send(handler, 'GET', '/me', headers: {'authorization': _basicOf('$i')}),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 500));
    held.complete();
    final statuses = [for (final call in calls) (await call).status];

    expect(checked, lessThanOrEqualTo(20), reason: 'statuses $statuses');
    expect(statuses.where((status) => status == 429), isNotEmpty);
  });

  test('gives back the count of a password that holds', () async {
    final handler = _basicGuarded(Future<void>.value(), () {});

    final statuses = await _statuses(
      handler,
      'GET',
      '/me',
      25,
      headers: {'authorization': _basicOf('right')},
    );

    expect(statuses, everyElement(200));
    expect(limiter.counts['unproven:ip:127.0.0.1'] ?? 0, 0);
  });

  test(
    'blocks an address after twenty wrong tokens, before reading one',
    () async {
      final wrong = await _statuses(
        _guarded(),
        'GET',
        '/me',
        20,
        headers: {'authorization': 'Bearer guess'},
      );
      final blocked = await send(
        _guarded(),
        'GET',
        '/me',
        headers: {'authorization': 'Bearer good'},
      );

      expect(wrong, everyElement(401));
      expect(blocked.status, 429);
      expect(limiter.counts['unproven:ip:127.0.0.1'], 20);
    },
  );

  test('never charges a request that presents no credentials', () async {
    final bare = await _statuses(_guarded(), 'GET', '/me', 25);
    final noSecret = await _statuses(_serving(), 'POST', '/job', 25);
    final unreadable = await _statuses(
      _guarded(),
      'GET',
      '/me',
      25,
      headers: {'authorization': 'Basic Zm9v'},
    );
    final allowed = await send(
      _guarded(),
      'GET',
      '/me',
      headers: {'authorization': 'Bearer good'},
    );

    expect(bare, everyElement(401));
    expect(noSecret, everyElement(401));
    expect(unreadable, everyElement(401));
    expect(allowed.status, 200);
    expect(
      limiter.counts.keys.where((key) => key.startsWith('unproven')),
      isEmpty,
    );
  });

  test('never charges an authenticated route reached without an account '
      'or any credentials', () async {
    final router = RouteTable([
      ScribeRoute('/me', Endpoints([_Me()])),
    ]);
    final handler = const Pipeline().addMiddleware(requestScope()).addHandler(router.call);

    final statuses = await _statuses(handler, 'GET', '/me', 25);

    expect(statuses, everyElement(401));
    expect(
      limiter.counts.keys.where((key) => key.startsWith('unproven')),
      isEmpty,
    );
  });

  test(
    'refuses a blocked address even when it presents no credentials',
    () async {
      await _statuses(
        _guarded(),
        'GET',
        '/me',
        20,
        headers: {'authorization': 'Bearer guess'},
      );

      final bare = await send(_guarded(), 'GET', '/me');
      final noSecret = await send(_serving(), 'POST', '/job');

      expect(bare.status, 429);
      expect(noSecret.status, 429);
    },
  );

  test(
    'refuses every proof with 503 while Valkey cannot be reached, and '
    'serves a route open to anyone',
    () async {
      final unreachable = ValkeyClient(
        ValkeyUrl.parse('valkey://127.0.0.1:1?connect_timeout_ms=200'),
      );
      addTearDown(unreachable.close);
      final blind = ValkeyRateLimiter(unreachable);
      RateLimiter.port = blind.hit;
      RateLimiter.peekPort = blind.peek;

      final secret = await send(
        _serving(),
        'POST',
        '/job',
        headers: {'x-internal-secret': 's3cret'},
      );
      final token = await send(
        _guarded(),
        'GET',
        '/me',
        headers: {'authorization': 'Bearer good'},
      );
      final open = await send(_serving(), 'GET', '/open');

      expect(secret.status, 503);
      expect(secret.headers['retry-after'], '60');
      expect(token.status, 503);
      expect(token.headers['retry-after'], '60');
      expect(open.status, 200);
    },
  );

  test('never charges a proven caller, nor a route open to anyone', () async {
    await _statuses(
      _serving(),
      'POST',
      '/job',
      3,
      headers: {'x-internal-secret': 's3cret'},
    );
    await _statuses(_serving(), 'GET', '/open', 3);
    await _statuses(
      _guarded(),
      'GET',
      '/me',
      3,
      headers: {'authorization': 'Bearer good'},
    );

    expect(
      limiter.counts.keys.where((key) => key.startsWith('unproven')),
      isEmpty,
    );
  });
}
