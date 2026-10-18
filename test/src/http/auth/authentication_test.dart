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

import 'package:scribe/scribe.dart';
import 'package:test/test.dart';

import '../../support/engine_mode.dart';
import '../../support/serving.dart';

final class _User {
  const _User(this.name);

  final String name;
}

Future<(int, String)> _call(
  Handler handler,
  Map<String, String> headers,
) async {
  final server = await serve(handler, InternetAddress.loopbackIPv4, 0);
  final client = HttpClient();
  try {
    final request = await client.get('127.0.0.1', server.port, '/');
    headers.forEach(request.headers.set);
    final response = await request.close();
    return (response.statusCode, await utf8.decodeStream(response));
  } finally {
    client.close(force: true);
    await server.close(force: true);
  }
}

Response _greet(RequestContext context) {
  return Response(body: 'hello ${context.read<_User>().name}');
}

String _basic(String credentials) =>
    'Basic ${base64Encode(utf8.encode(credentials))}';

void main() {
  group('basicAuthentication', () {
    final handler = _greet.use(
      basicAuthentication<_User>(
        authenticator: (context, username, password) async =>
            password == 'p:w' ? _User(username) : null,
      ),
    );

    test('provides the user of valid credentials', () async {
      expect(await _call(handler, {'Authorization': _basic('ada:p:w')}), (
        200,
        'hello ada',
      ));
    });

    test(
      'answers 401 without, with wrong or with undecodable credentials',
      () async {
        for (final headers in [
          <String, String>{},
          {'Authorization': _basic('ada:nope')},
          {'Authorization': _basic('no colon')},
          {'Authorization': 'Basic %%%'},
          {'Authorization': 'Bearer token'},
        ]) {
          expect((await _call(handler, headers)).$1, 401, reason: '$headers');
        }
      },
    );

    test('still accepts the older userFromCredentials', () async {
      final older = _greet.use(
        basicAuthentication<_User>(
          // ignore: deprecated_member_use_from_same_package
          userFromCredentials: (username, password) async => _User(username),
        ),
      );

      expect(await _call(older, {'Authorization': _basic('bob:x')}), (
        200,
        'hello bob',
      ));
    });
  });

  group('bearerAuthentication', () {
    final handler = _greet.use(
      bearerAuthentication<_User>(
        authenticator: (context, token) async =>
            token == 'good' ? const _User('ada') : null,
        applies: (context) async => context.request.headers['x-public'] == null,
      ),
    );

    test('provides the user of a valid token', () async {
      expect(await _call(handler, {'Authorization': 'Bearer good'}), (
        200,
        'hello ada',
      ));
    });

    test(
      'reads the token of a WebSocket upgrade in its subprotocols',
      () async {
        expect(
          await _call(handler, {
            'Upgrade': 'websocket',
            'Sec-WebSocket-Protocol': 'scribe, bearer.good',
          }),
          (200, 'hello ada'),
        );
        expect(
          (await _call(handler, {
            'Sec-WebSocket-Protocol': 'scribe, bearer.good',
          })).$1,
          401,
        );
      },
      skip: socketsOnShelfOnly,
    );

    test('answers 401 without or with a wrong token', () async {
      expect((await _call(handler, {})).$1, 401);
      expect((await _call(handler, {'Authorization': 'Bearer bad'})).$1, 401);
    });

    test('answers 401 with the JSON of an unauthenticated refusal', () async {
      expect(jsonDecode((await _call(handler, {})).$2), {
        'error': {
          'kind': 'unauthenticated',
          'message': 'This request carries no credentials that read.',
        },
      });
      expect(
        jsonDecode((await _call(handler, {'Authorization': 'Bearer bad'})).$2),
        {
          'error': {
            'kind': 'unauthenticated',
            'message': 'These credentials belong to no one.',
          },
        },
      );
    });

    test('lets a request through when it does not apply', () async {
      Response open(RequestContext context) => Response(body: 'open');

      expect(
        await _call(
          open.use(
            bearerAuthentication<_User>(
              authenticator: (context, token) async => null,
              applies: (context) async => false,
            ),
          ),
          {},
        ),
        (200, 'open'),
      );
    });
  });

  group('cookieAuthentication', () {
    final handler = _greet.use(
      cookieAuthentication<_User>(
        authenticator: (context, cookies) async =>
            cookies['session'] == 'a=b' ? _User(cookies['name']!) : null,
      ),
    );

    test(
      'provides the user of valid cookies, values holding = included',
      () async {
        expect(
          await _call(handler, {'Cookie': 'name=ada; session=a=b'}),
          (200, 'hello ada'),
        );
      },
    );

    test('answers 401 without or with wrong cookies', () async {
      expect((await _call(handler, {})).$1, 401);
      expect((await _call(handler, {'Cookie': 'session=x'})).$1, 401);
    });

    test('refuses a page of another site that changes something', () async {
      var asked = 0;
      Environment.current = Environment({
        'CORS_ORIGINS': 'https://app.example.com',
      });
      addTearDown(() => Environment.current = Environment({}));
      final guarded = _greet.use(
        cookieAuthentication<_User>(
          authenticator: (context, cookies) async {
            asked++;
            return const _User('ada');
          },
        ),
      );
      Future<int> status(String method, Map<String, String> headers) async {
        final reply = await send(
          guarded,
          method,
          '/',
          headers: {'cookie': 'session=s', ...headers},
        );
        return reply.status;
      }

      for (final (method, headers) in [
        (
          'POST',
          {'sec-fetch-site': 'cross-site', 'origin': 'https://evil.test'},
        ),
        (
          'DELETE',
          {'sec-fetch-site': 'same-site', 'origin': 'https://x.example.com'},
        ),
        ('PUT', {'sec-fetch-site': 'cross-site', 'origin': 'null'}),
        ('PATCH', {'sec-fetch-site': 'cross-site'}),
        ('POST', {'origin': 'https://evil.test', 'host': 'api.example.com'}),
        if (!onEngine)
          (
            'GET',
            {
              'sec-fetch-site': 'cross-site',
              'origin': 'https://evil.test',
              'upgrade': 'websocket',
            },
          ),
      ]) {
        expect(await status(method, headers), 403, reason: '$method $headers');
      }
      expect(asked, 0);

      for (final (method, headers) in [
        ('POST', {'sec-fetch-site': 'same-origin'}),
        ('POST', <String, String>{}),
        (
          'POST',
          {
            'sec-fetch-site': 'cross-site',
            'origin': 'https://app.example.com',
          },
        ),
        (
          'POST',
          {'origin': 'https://api.example.com', 'host': 'api.example.com'},
        ),
        (
          'GET',
          {'sec-fetch-site': 'cross-site', 'origin': 'https://evil.test'},
        ),
      ]) {
        expect(await status(method, headers), 200, reason: '$method $headers');
      }
    });

    test('does not check a request it does not apply to', () async {
      final open = _greet.use(
        cookieAuthentication<_User>(
          authenticator: (context, cookies) async => null,
          applies: (context) async => false,
        ),
      );

      final reply = await send(
        open.use(provider<_User>((context) => const _User('guest'))),
        'POST',
        '/',
        headers: {
          'sec-fetch-site': 'cross-site',
          'origin': 'https://evil.test',
        },
      );

      expect(reply.status, 200);
    });
  });
}
