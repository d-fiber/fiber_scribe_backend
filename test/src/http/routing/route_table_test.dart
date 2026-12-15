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

final class _Posted extends Post<void> {
  @override
  Future<Result<String>> call(RequestContext<void> context) async =>
      Ok('${context.request.params['id']} ${await context.request.body()}');
}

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
      expect(reply.body, missingBody);
      expect(calls, isEmpty);
    });

    test('answers 405 to a method scribe does not know', () async {
      final table = RouteTable([ScribeRoute('/', _echo('root'))]);

      expect((await send(table.call, 'TRACE', '/')).status, 405);
    });

    test('lets an enclosing handler go on when it finds nothing', () async {
      final table = RouteTable([ScribeRoute('/a', _echo('a'))]);
      Future<Response> handler(RequestContext context) async {
        final response = await table.call(context);
        return identical(response, RouteTable.routeNotFound) ? Response(body: 'b') : response;
      }

      final reply = await send(handler, 'GET', '/b');

      expect(reply.body, 'b');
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
  group('RouteTable, in place of the hand-written router', () {
    test('answers HEAD for a GET route with its headers and no body', () async {
      final table = RouteTable([ScribeRoute('/hello', _echo('hello'))]);

      final reply = await send(table.call, 'HEAD', '/hello');

      expect(reply.status, 200);
      expect(reply.body, isEmpty);
    });

    test('takes one whole segment for a parameter, all the rest for a free one', () async {
      final table = RouteTable([
        ScribeRoute('/hello/<name>', _echo('hello')),
        ScribeRoute('/files/<rest|.*>', _echo('files')),
      ]);

      final whole = await send(table.call, 'GET', '/hello/ada');
      final statuses = [
        for (final path in ['/hello/', '/hello/a/b', '/hello']) (await send(table.call, 'GET', path)).status,
      ];
      final empty = await send(table.call, 'GET', '/files/');
      final rest = await send(table.call, 'GET', '/files/a/b');

      expect(whole.body, contains('params={name: ada}'));
      expect(statuses, [404, 404, 404]);
      expect(empty.body, contains('params={rest: }'));
      expect(rest.body, contains('params={rest: a/b}'));
    });

    test('matches the literal text of a route exactly', () async {
      final table = RouteTable([
        ScribeRoute('/a.b/<id>', _echo('dotted')),
        ScribeRoute('/users', _echo('users')),
      ]);

      final dotted = await send(table.call, 'GET', '/a.b/7');
      final statuses = [
        for (final path in ['/aXb/7', '/users/', '/usersx']) (await send(table.call, 'GET', path)).status,
      ];

      expect(dotted.body, startsWith('dotted '));
      expect(statuses, [404, 404, 404]);
    });

    test('gives the url after the folder, its query included', () async {
      final table = RouteTable([
        ScribeRoute('/users/<user>/groups/<group>', _echo('group'), folder: '/users/<user>/groups'),
      ]);

      final reply = await send(table.call, 'GET', '/users/ada/groups/a?b=c');

      expect(reply.body, contains('url=a?b=c'));
      expect(reply.body, contains('mounted={user: ada}'));
    });

    test('keeps a body read above for a route below a folder', () async {
      final table = RouteTable([
        ScribeRoute('/items/<id>', Endpoints([_Posted()]), folder: '/items'),
      ]);
      Handler readFirst(Handler handler) => (context) async {
        await context.request.body();
        return handler(context);
      };

      final reply = await send(table.call.use(readFirst), 'POST', '/items/7', body: 'sent');

      expect(reply.body, '7 sent');
    });
  });
}
