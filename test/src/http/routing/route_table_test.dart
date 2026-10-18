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

import 'package:scribe/scribe.dart';
import 'package:scribe/src/http/runtime.dart' show MatchedRoute;
import 'package:test/test.dart';

import '../../support/serving.dart';

final class _Echo extends Get<void> {
  _Echo(this.name);

  final String name;

  @override
  Result<String> call(RequestContext<void> context) => Ok(
    '$name url=${context.request.url} '
    'params=${context.request.params} '
    'mounted=${context.mountedParams}',
  );
}

Endpoints _echo(String name) => Endpoints([_Echo(name)]);

Middleware _counting(List<String> calls, String name) {
  return (handler) => (context) {
    calls.add(name);
    return handler(context);
  };
}

void main() {
  group('RouteTable', () {
    test('answers a route without parameters before one with them', () async {
      final table = RouteTable([
        ScribeRoute('/users/<id>', _echo('user'), folder: '/users'),
        ScribeRoute('/users/new', _echo('new'), folder: '/users'),
      ]);

      expect(
        (await send(table.call, 'GET', '/users/new')).body,
        startsWith('new '),
      );
      expect(
        (await send(table.call, 'GET', '/users/7')).body,
        startsWith('user '),
      );
    });

    test('tries the routes with parameters in the order given', () async {
      final table = RouteTable([
        ScribeRoute('/<a>/x', _echo('first')),
        ScribeRoute('/users/<id>', _echo('second'), folder: '/users'),
      ]);

      expect(
        (await send(table.call, 'GET', '/users/x')).body,
        startsWith('first '),
      );
    });

    test(
      'reads the url and the parameters of a folder as a mount gave them',
      () async {
        final table = RouteTable([
          ScribeRoute(
            '/users/<user>/posts/<id>',
            _echo('post'),
            folder: '/users/<user>/posts',
          ),
        ]);

        final reply = await send(
          table.call,
          'GET',
          '/users/ada/posts/7?full=1',
        );

        expect(
          reply.body,
          'post url=7?full=1 params={id: 7} mounted={user: ada}',
        );
      },
    );

    test('answers the index of a folder with and without its slash', () async {
      final index = _echo('users');
      final table = RouteTable([
        ScribeRoute('/users', index, folder: '/users'),
        ScribeRoute('/users/', index, folder: '/users'),
        ScribeRoute('/', _echo('root')),
      ]);

      expect(
        (await send(table.call, 'GET', '/users')).body,
        'users url= params={} mounted={}',
      );
      expect(
        (await send(table.call, 'GET', '/users/')).body,
        'users url= params={} mounted={}',
      );
      expect(
        (await send(table.call, 'GET', '/')).body,
        'root url= params={} mounted={}',
      );
    });

    test('runs the middleware of the route that answers, once each', () async {
      final calls = <String>[];
      final table = RouteTable([
        ScribeRoute(
          '/users/<id>',
          _echo('user'),
          folder: '/users',
          middleware: [_counting(calls, 'global'), _counting(calls, 'users')],
        ),
        ScribeRoute(
          '/',
          _echo('root'),
          middleware: [_counting(calls, 'global')],
        ),
      ]);

      await send(table.call, 'GET', '/users/7');

      expect(calls, ['global', 'users']);
    });

    test('answers a path no route serves without any middleware', () async {
      final calls = <String>[];
      final table = RouteTable([
        ScribeRoute(
          '/users/<id>',
          _echo('user'),
          folder: '/users',
          middleware: [_counting(calls, 'users')],
        ),
      ]);

      final reply = await send(table.call, 'GET', '/users/7/more');

      expect(reply.status, 404);
      expect(reply.body, 'Route not found');
      expect(calls, isEmpty);
    });

    test('answers 405 to a method scribe does not know', () async {
      final table = RouteTable([ScribeRoute('/', _echo('root'))]);

      expect((await send(table.call, 'TRACE', '/')).status, 405);
    });

    test('lets an enclosing router go on when it finds nothing', () async {
      final table = RouteTable([ScribeRoute('/a', _echo('a'))]);
      final router = Router()
        ..mount('/', table.call)
        ..get('/b', (RequestContext context) => Response(body: 'b'));

      expect((await send(router.call, 'GET', '/b')).body, 'b');
    });

    test('names the route that answered in the metrics', () async {
      final record = MatchedRoute();
      final table = RouteTable([
        ScribeRoute('/users/<id>', _echo('user'), folder: '/users'),
      ]);

      await send(
        (context) => record.recordIn(() => table(context)),
        'GET',
        '/users/7',
      );

      expect(record.pattern, '/users/<id>');
    });

    test('refuses two routes with the same pattern', () {
      expect(
        () => RouteTable([
          ScribeRoute('/a', _echo('a')),
          ScribeRoute('/a', _echo('b')),
        ]),
        throwsArgumentError,
      );
    });
  });

  group('ScribeRoute', () {
    test('matches as the engine does', () async {
      final table = RouteTable([
        ScribeRoute('/codes/<code|[0-9]{3}>', _echo('code')),
        ScribeRoute('/static/<rest|.*>', _echo('static')),
        ScribeRoute('/files/<name>.txt', _echo('file')),
        ScribeRoute('/a.b/<id>/c', _echo('escaped')),
      ]);

      expect(
        (await send(table.call, 'GET', '/codes/404')).body,
        startsWith('code '),
      );
      expect((await send(table.call, 'GET', '/codes/4040')).status, 404);
      expect(
        (await send(table.call, 'GET', '/static/css/site.css')).body,
        'static url=static/css/site.css params={rest: css/site.css} mounted={}',
      );
      expect(
        (await send(table.call, 'GET', '/static/')).body,
        contains('params={rest: }'),
      );
      expect(
        (await send(table.call, 'GET', '/files/notes.txt')).body,
        contains('params={name: notes}'),
      );
      expect(
        (await send(table.call, 'GET', '/files/a%2Fb.txt')).body,
        contains('params={name: a%2Fb}'),
      );
      expect((await send(table.call, 'GET', '/axb/1/c')).status, 404);
    });

    test('refuses the patterns the engine refuses', () {
      for (final pattern in [
        'users',
        '/users/<id',
        '/users/id>',
        '/users/<1d>',
        '/users/<user-id>',
        '/<a>/<a>',
        '/<a|(x)>',
        '/<a|[>',
      ]) {
        expect(
          () => ScribeRoute(pattern, _echo('x')),
          throwsArgumentError,
          reason: pattern,
        );
      }
    });

    test('refuses a folder that does not start its pattern', () {
      expect(
        () => ScribeRoute('/users/<id>', _echo('x'), folder: '/teams'),
        throwsArgumentError,
      );
      expect(
        () => ScribeRoute('/users2/<id>', _echo('x'), folder: '/users'),
        throwsArgumentError,
      );
    });
  });
}
