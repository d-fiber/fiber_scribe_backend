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
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../support/serving.dart';

final class _Facts extends Get<void> {
  @override
  Result call(RequestContext<void> context) => Ok({
    'caller': '${context.caller.runtimeType}',
    'account': context.account?.id,
    'requestId': context.requestId,
    'ip': context.ip,
    'method': context.method.value,
    'path': context.path,
    'header': context.header('X-Api-Key'),
    'query': context.query('sort'),
  });
}

final class _Params extends Get<void> {
  @override
  Result call(RequestContext<void> context) => Ok({'user': context.param('user'), 'name': context.param('name')});
}

final class _AdminOnly extends Get<void> {
  @override
  Result call(RequestContext<void> context) => Ok(context.requireRole('admin').origin);
}

final class _ServiceOnly extends Get<void> {
  @override
  AllowedCaller get caller => AllowedCaller.service;

  @override
  Result call(RequestContext<void> context) => Ok(context.requireService().origin);
}

Handler _serving({Caller? signedIn}) {
  final router = RouteTable([
    ScribeRoute('/facts/<id>', Endpoints([_Facts()])),
    ScribeRoute('/admin', Endpoints([_AdminOnly()])),
    ScribeRoute('/service', Endpoints([_ServiceOnly()])),
  ]);
  return const Pipeline()
      .addMiddleware(requestScope())
      .addMiddleware(
        (handler) => (context) {
          if (signedIn != null) RequestScope.current!.identify(signedIn);
          return handler(context);
        },
      )
      .addHandler(router.call);
}

const internalErrorBody = '{"error":{"kind":"internal","message":"Internal Server Error"}}';

const _admin = AuthenticatedCaller(id: 'ana', role: 'admin');
const _member = AuthenticatedCaller(id: 'bob', role: 'member');

void main() {
  setUpAll(() {
    Environment.current = Environment({'INTERNAL_SECRET': 's3cret'});
  });

  group('RequestContext', () {
    test('answers what the request and its scope carry', () async {
      final reply = await send(
        _serving(signedIn: _admin),
        'GET',
        '/facts/7?sort=title',
        headers: {'x-api-key': 'k1'},
      );
      final facts = jsonDecode(reply.body) as Map<String, Object?>;

      expect(facts, {
        'caller': 'AuthenticatedCaller',
        'account': 'ana',
        'requestId': reply.headers['x-request-id'],
        'ip': '127.0.0.1',
        'method': 'GET',
        'path': '/facts/7',
        'header': 'k1',
        'query': 'title',
      });
      expect(facts['requestId'], isNotEmpty);
    });

    test(
      'gives the path parameters as they were sent, percent-encoded',
      () async {
        final app = RouteTable([
          ScribeRoute('/users/<user>/files/<name>', Endpoints([_Params()]), folder: '/users/<user>'),
        ]);

        final reply = await send(
          app.call,
          'GET',
          '/users/ana%20b/files/..%2Fsecret%00.txt',
        );

        expect(jsonDecode(reply.body), {
          'user': 'ana%20b',
          'name': '..%2Fsecret%00.txt',
        });
      },
    );

    test('is anonymous, with no account, when nobody signed in', () async {
      final reply = await send(_serving(), 'GET', '/facts/7');
      final facts = jsonDecode(reply.body) as Map<String, Object?>;

      expect(facts['caller'], 'AnonymousCaller');
      expect(facts['account'], isNull);
      expect(facts['header'], isNull);
    });

    test('proves a role, and denies another account with a 403', () async {
      final admin = await send(_serving(signedIn: _admin), 'GET', '/admin');
      final member = await send(_serving(signedIn: _member), 'GET', '/admin');

      expect(admin.body, 'role:admin');
      expect(member.status, 403);
    });

    test('proves a service that showed the internal secret', () async {
      final reply = await send(
        _serving(),
        'GET',
        '/service',
        headers: {'x-internal-secret': 's3cret'},
      );

      expect(reply.body, 'service');
    });

    test('has no request id outside a scope', () async {
      final router = RouteTable([
        ScribeRoute('/facts/<id>', Endpoints([_Facts()])),
      ]);

      expect((await send(router.call, 'GET', '/facts/7')).status, 500);
    });
  });

  group('requestScope', () {
    test('trusts as many proxies as TRUSTED_PROXY_HOPS says', () async {
      Future<Object?> ipBehind(Map<String, String> variables) async {
        Environment.current = Environment(variables);
        final reply = await send(
          _serving(),
          'GET',
          '/facts/7',
          headers: {'x-forwarded-for': '6.6.6.6, 203.0.113.7'},
        );
        return (jsonDecode(reply.body) as Map<String, Object?>)['ip'];
      }

      expect(await ipBehind({}), '127.0.0.1');
      expect(await ipBehind({'TRUSTED_PROXY_HOPS': '1'}), '203.0.113.7');
      expect(await ipBehind({'TRUSTED_PROXY_HOPS': '2'}), '6.6.6.6');
      expect(await ipBehind({'TRUSTED_PROXY_HOPS': '3'}), '127.0.0.1');
      Environment.current = Environment({'TRUSTED_PROXY_HOPS': '-1'});
      expect(requestScope, throwsArgumentError);
      Environment.current = Environment({'INTERNAL_SECRET': 's3cret'});
    });

    test('answers a failure with a 500 that carries its request id, and logs '
        'it masked', () async {
      final log = LogRecorder();
      Logger.configure(sink: log.call, format: LogFormat.json);
      addTearDown(Logger.reset);
      final handler = const Pipeline()
          .addMiddleware(requestScope())
          .addHandler((context) => throw StateError('password=hunter2'));

      final reply = await send(handler, 'GET', '/fails?token=abc123');

      expect(reply.status, 500);
      expect(reply.headers['content-type'], startsWith('application/json'));
      expect(reply.body, internalErrorBody);
      final entry = log.entries.single;
      expect(entry['request_id'], reply.headers['x-request-id']);
      expect(entry['request_id'], isNotNull);
      expect(entry['path'], '/fails');
      expect(
        log.lines.single,
        allOf(isNot(contains('hunter2')), isNot(contains('abc123'))),
      );
    });

    test('reads an address a proxy wrote with its port', () async {
      Environment.current = Environment({'TRUSTED_PROXY_HOPS': '1'});
      addTearDown(
        () => Environment.current = Environment({'INTERNAL_SECRET': 's3cret'}),
      );
      Future<Object?> ipOf(String forwarded) async {
        final reply = await send(
          _serving(),
          'GET',
          '/facts/7',
          headers: {'x-forwarded-for': forwarded},
        );
        return (jsonDecode(reply.body) as Map<String, Object?>)['ip'];
      }

      expect(await ipOf('203.0.113.7:51234'), '203.0.113.7');
      expect(await ipOf('[2001:db8::7]:443'), '2001:db8::7');
      expect(await ipOf('[2001:db8::7]'), '2001:db8::7');
      expect(await ipOf('2001:db8::7'), '2001:db8::7');
      expect(await ipOf('6.6.6.6, 203.0.113.7:51234'), '203.0.113.7');
    });
  });

  group('TestRequestContext', () {
    test('signs the route in as its caller, with the rules of a server', () {
      final admin = TestRequestContext(path: '/', caller: _admin).context;
      final anyone = TestRequestContext(path: '/?sort=title').context;

      expect(admin.account?.id, 'ana');
      expect(admin.requireRole('admin').origin, 'role:admin');
      expect(admin.requireService, throwsA(isA<Refusal>()));
      expect(anyone.caller, Caller.anonymous);
      expect(anyone.query('sort'), 'title');
      expect(anyone.requestId, 'test-request');
    });
  });
}
