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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:test/test.dart';

import '../../support/serving.dart';

final class _Who extends Get<void> {
  _Who(this.caller);

  @override
  final AllowedCaller caller;

  @override
  Future<bool> verify(RequestContext context) async => context.request.headers['x-signature'] == 'signed';

  @override
  Result call(RequestContext<void> context) => Ok('${RequestScope.current?.caller.runtimeType}');
}

final class _Anyone extends Get<void> {
  @override
  Result call(RequestContext<void> context) => const Ok(null);
}

final class _Job extends Internal<Map<String, Object?>> {
  @override
  Result call(RequestContext<Map<String, Object?>> context) => Ok({
    'got': context.body,
    'caller': '${context.caller.runtimeType}',
  });
}

Future<Reply> _job(String method, {String? secret}) {
  final router = RouteTable([
    ScribeRoute('/job', Endpoints([_Job()])),
  ]);
  return send(
    const Pipeline().addMiddleware(requestScope()).addHandler(router.call),
    method,
    '/job',
    body: method == 'POST' ? '{"n":1}' : null,
    headers: {'x-internal-secret': ?secret},
  );
}

const _account = AuthenticatedCaller(id: 'ana', role: 'member');

Handler _serving(AllowedCaller caller, {bool signedIn = false}) {
  final router = RouteTable([
    ScribeRoute('/who', Endpoints([_Who(caller)])),
  ]);
  return const Pipeline()
      .addMiddleware(requestScope())
      .addMiddleware(
        (handler) => (context) {
          if (signedIn) RequestScope.current!.identify(_account);
          return handler(context);
        },
      )
      .addHandler(router.call);
}

Future<Reply> _ask(
  AllowedCaller caller, {
  bool signedIn = false,
  Map<String, String> headers = const {},
}) {
  return send(
    _serving(caller, signedIn: signedIn),
    'GET',
    '/who',
    headers: headers,
  );
}

void main() {
  setUpAll(() {
    Environment.current = Environment({'INTERNAL_SECRET': 's3cret'});
  });

  group('callers', () {
    test('lets anyone through a route that allows anonymous', () async {
      final reply = await _ask(AllowedCaller.anonymous);

      expect(reply.status, 200);
      expect(reply.body, 'AnonymousCaller');
    });

    test('answers 401 to a caller the route does not allow', () async {
      final reply = await _ask(AllowedCaller.authenticated);

      expect(reply.status, 401);
      expect(reply.body, contains('"kind":"unauthenticated"'));
      expect(
        reply.body,
        contains('This route allows authenticated callers only.'),
      );
    });

    test('takes the account a middleware recorded', () async {
      final reply = await _ask(AllowedCaller.authenticated, signedIn: true);

      expect(reply.status, 200);
      expect(reply.body, 'AuthenticatedCaller');
    });

    test('takes a service that proves the internal secret', () async {
      final right = await _ask(
        AllowedCaller.service,
        headers: {'x-internal-secret': 's3cret'},
      );
      final wrong = await _ask(
        AllowedCaller.service,
        headers: {'x-internal-secret': 's3crex'},
      );

      expect(right.status, 200);
      expect(right.body, 'ServiceCaller');
      expect(wrong.status, 401);
    });

    test('takes a webhook whose signature verify accepts', () async {
      final signed = await _ask(
        AllowedCaller.webhook,
        headers: {'x-signature': 'signed'},
      );
      final unsigned = await _ask(AllowedCaller.webhook);

      expect(signed.body, 'WebhookCaller');
      expect(unsigned.status, 401);
    });

    test('lets anyone through a route that does not override caller', () {
      expect(_Anyone().caller, AllowedCaller.anonymous);
    });

    test('refuses an account on a route for services', () async {
      final reply = await _ask(AllowedCaller.service, signedIn: true);

      expect(reply.status, 401);
    });
  });

  group('Internal', () {
    test('answers a POST that carries the internal secret', () async {
      final reply = await _job('POST', secret: 's3cret');

      expect(reply.status, 200);
      expect(jsonDecode(reply.body), {
        'got': {'n': 1},
        'caller': 'ServiceCaller',
      });
    });

    test('refuses a POST without the secret, and other methods', () async {
      expect((await _job('POST')).status, 401);
      expect((await _job('POST', secret: 'guess')).status, 401);
      expect((await _job('GET', secret: 's3cret')).status, 405);
      expect(_Job().caller, AllowedCaller.service);
    });
  });

  group('Caller', () {
    const ana = AuthenticatedCaller(id: 'ana', role: 'admin');

    test('gives its account only to an authenticated caller', () {
      expect(ana.account, same(ana));
      expect(Caller.anonymous.account, isNull);
      expect(Caller.service.account, isNull);
      expect(Caller.webhook.account, isNull);
    });

    test('proves a role only for an account of that role', () {
      expect(ana.requireRole('admin').origin, 'role:admin');
      expect(() => ana.requireRole('member'), throwsA(isA<Refusal>()));
      expect(
        () => Caller.service.requireRole('admin'),
        throwsA(isA<Refusal>()),
      );
    });

    test('proves a service only for the service caller', () {
      expect(Caller.service.requireService().origin, 'service');
      expect(ana.requireService, throwsA(isA<Refusal>()));
      expect(Caller.webhook.requireService, throwsA(isA<Refusal>()));
    });
  });

  group('sameSecret', () {
    test('accepts the secret only, whatever its length', () {
      expect(sameSecret('s3cret', 's3cret'), isTrue);
      expect(sameSecret('s3cret', 's3crex'), isFalse);
      expect(sameSecret('s3cret', 's3cre'), isFalse);
      expect(sameSecret('s3cret', 's3crets'), isFalse);
      expect(sameSecret('s3cret', ''), isFalse);
      expect(sameSecret('', ''), isFalse);
    });

    test('refuses anything against an empty secret, without throwing', () {
      expect(sameSecret('', 'guess'), isFalse);
    });
  });
}
