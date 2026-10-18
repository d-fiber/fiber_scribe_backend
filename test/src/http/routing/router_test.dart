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
import 'package:shelf/shelf.dart' as shelf;
import 'package:test/test.dart';

import '../../support/engine_mode.dart';
import '../../support/serving.dart';

void main() {
  group('Router', () {
    test('answers each verb only on the route declared for it', () async {
      final router = Router()
        ..post('/items', (RequestContext context) => Response(body: 'post'))
        ..put('/items', (RequestContext context) => Response(body: 'put'))
        ..patch('/items', (RequestContext context) => Response(body: 'patch'))
        ..delete('/items', (RequestContext context) => Response(body: 'delete'))
        ..options(
          '/items',
          (RequestContext context) => Response(body: 'options'),
        );

      for (final verb in ['POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS']) {
        final reply = await send(router.call, verb, '/items');
        expect(reply.body, verb.toLowerCase(), reason: 'for $verb');
      }
      final get = await send(router.call, 'GET', '/items');
      expect(get.status, 404);
      expect(get.body, 'Route not found');
    });

    test('answers HEAD for a GET route with the headers and no body', () async {
      final router = Router()
        ..get('/hello', (RequestContext context) => Response(body: 'hello'));

      final reply = await send(router.call, 'HEAD', '/hello');

      expect(reply.status, 200);
      expect(reply.body, isEmpty);
    });

    test('all answers every method', () async {
      final router = Router()
        ..all('/any', (RequestContext context) {
          return Response(body: context.request.method.value);
        });

      expect((await send(router.call, 'DELETE', '/any')).body, 'DELETE');
      expect((await send(router.call, 'GET', '/any')).body, 'GET');
    });

    test('passes each parameter as a string argument, in path order', () async {
      final router = Router()
        ..get(
          '/users/<user>/groups/<group|[0-9]+>',
          (RequestContext context, String user, String group) {
            return Response(body: '$user in $group ${context.request.params}');
          },
        );

      final reply = await send(router.call, 'GET', '/users/ada/groups/42');
      final refused = await send(router.call, 'GET', '/users/ada/groups/x');

      expect(reply.body, 'ada in 42 {user: ada, group: 42}');
      expect(refused.status, 404);
    });

    test('passes three and four parameters, in path order', () async {
      final router = Router()
        ..get(
          '/<a>/<b>/<c>',
          (RequestContext context, String a, String b, String c) =>
              Response(body: '$a$b$c'),
        )
        ..get(
          '/<a>/<b>/<c>/<d>',
          (RequestContext context, String a, String b, String c, String d) =>
              Response(body: '$a$b$c$d'),
        );

      expect((await send(router.call, 'GET', '/x/y/z')).body, 'xyz');
      expect((await send(router.call, 'GET', '/w/x/y/z')).body, 'wxyz');
    });

    test('calls a handler of another shape with every parameter', () async {
      final router = Router()
        ..get(
          '/<a>/<b>/<c>/<d>/<e>',
          (
            RequestContext context,
            String a,
            String b,
            String c,
            String d,
            String e,
          ) => Response(body: '$a$b$c$d$e'),
        )
        ..get('/untyped/<id>', (dynamic context, dynamic id) {
          return Response(body: 'untyped $id');
        });

      expect((await send(router.call, 'GET', '/v/w/x/y/z')).body, 'vwxyz');
      expect((await send(router.call, 'GET', '/untyped/7')).body, 'untyped 7');
    });

    test(
      'a Handler with parameters in its route reads them from params',
      () async {
        final router = Router()
          ..get('/items/<id>', (RequestContext context) {
            return Response(body: context.request.params['id']);
          });

        expect((await send(router.call, 'GET', '/items/7')).body, '7');
      },
    );

    test('keeps a parameter percent-encoded, as the path carries it', () async {
      final router = Router()
        ..get('/hello/<name>', (RequestContext context, String name) {
          return Response(body: name);
        });

      expect((await send(router.call, 'GET', '/hello/a%20b')).body, 'a%20b');
    });

    test('takes one whole segment for a parameter that ends a route', () async {
      final router = Router()
        ..get('/hello/<name>', (RequestContext context, String name) {
          return Response(body: name);
        })
        ..get('/files/<rest|[^]*>', (RequestContext context, String rest) {
          return Response(body: 'rest "$rest"');
        });

      expect((await send(router.call, 'GET', '/hello/ada')).body, 'ada');
      expect((await send(router.call, 'GET', '/hello/')).status, 404);
      expect((await send(router.call, 'GET', '/hello/a/b')).status, 404);
      expect((await send(router.call, 'GET', '/hello')).status, 404);
      expect((await send(router.call, 'GET', '/files/')).body, 'rest ""');
      expect((await send(router.call, 'GET', '/files/a/b')).body, 'rest "a/b"');
    });

    test('matches the literal text of a route exactly', () async {
      final router = Router()
        ..get('/a.b/<id>', (RequestContext context, String id) {
          return Response(body: 'dotted $id');
        })
        ..get('/users', (context) => Response(body: 'users'));

      expect((await send(router.call, 'GET', '/a.b/7')).body, 'dotted 7');
      expect((await send(router.call, 'GET', '/aXb/7')).status, 404);
      expect((await send(router.call, 'GET', '/users')).body, 'users');
      expect((await send(router.call, 'GET', '/users/')).status, 404);
      expect((await send(router.call, 'GET', '/usersx')).status, 404);
    });

    test('answers 404 to an unknown method on an empty router', () async {
      expect(
        (await send(Router().call, 'TRACE', '/')).status,
        onEngine ? 405 : 404,
        reason: 'the engine refuses a method it does not know before routing',
      );
      expect(
        (await send(
          (Router()..get('/', (context) => Response())).call,
          'TRACE',
          '/',
        )).status,
        405,
      );
    });

    test('tries routes in the order they were added', () async {
      final router = Router()
        ..get('/items/new', (RequestContext context) => Response(body: 'form'))
        ..get('/items/<id>', (RequestContext context, String id) {
          return Response(body: 'item $id');
        });

      expect((await send(router.call, 'GET', '/items/new')).body, 'form');
      expect((await send(router.call, 'GET', '/items/3')).body, 'item 3');
    });

    test('answers 405 for a method scribe does not route', () async {
      final router = Router()
        ..all('/any', (RequestContext context) => Response());

      final reply = await send(router.call, 'TRACE', '/any');

      expect(reply.status, 405);
      expect(
        reply.body,
        onEngine ? engineMethodNotAllowed : 'Method not allowed',
      );
    });

    test('calls the notFoundHandler it was given', () async {
      final router = Router(
        notFoundHandler: (context) => Response(statusCode: 418, body: 'tea'),
      );

      final reply = await send(router.call, 'GET', '/nothing');

      expect(reply.status, 418);
      expect(reply.body, 'tea');
    });

    test('refuses a verb outside HttpMethod, which no request could reach', () {
      expect(
        () =>
            Router().add('TRACE', '/', (RequestContext context) => Response()),
        throwsArgumentError,
      );
      expect(
        () => Router().add('get', '/', (RequestContext context) => Response()),
        returnsNormally,
      );
    });

    test('refuses a route that does not start with a slash', () {
      expect(
        () => Router().get('items', (RequestContext context) => Response()),
        throwsArgumentError,
      );
      expect(
        () => Router().mount('items', (RequestContext context) => Response()),
        throwsArgumentError,
      );
    });

    test('refuses a parameter whose expression captures a group', () {
      expect(
        () => Router().get('/<id|(a)>', (RequestContext context) => Response()),
        throwsArgumentError,
      );
      expect(
        () =>
            Router().get('/<id|(?:a)>', (RequestContext context) => Response()),
        returnsNormally,
      );
    });

    test(
      'routeNotFound and methodNotAllowed can be read again and again',
      () async {
        for (final response in [
          Router.routeNotFound,
          Router.methodNotAllowed,
        ]) {
          final text = await response.body();
          expect(await response.body(), text);
          expect(await response.bytes().toList(), isNotEmpty);
          expect(await response.bytes().toList(), isNotEmpty);
          expect(await response.copyWith().body(), text);
          expect(await response.copyWith(body: 'other').body(), 'other');
        }
      },
    );
  });

  group('Router.mount', () {
    test('without a trailing slash, answers the prefix and below it', () async {
      final users = Router()
        ..get('/', (RequestContext context) => Response(body: 'all'))
        ..get('/<id>', (RequestContext context, String id) {
          return Response(body: 'user $id at ${context.request.url}');
        });
      final app = Router()..mount('/users', users.call);

      expect((await send(app.call, 'GET', '/users')).body, 'all');
      expect((await send(app.call, 'GET', '/users/7')).body, 'user 7 at 7');
    });

    test('with a trailing slash, answers only below the prefix', () async {
      final app = Router()
        ..mount('/files/', (RequestContext context) {
          return Response(body: 'file ${context.request.url}');
        });

      expect((await send(app.call, 'GET', '/files/a/b')).body, 'file a/b');
      expect((await send(app.call, 'GET', '/files')).status, 404);
    });

    test(
      'passes the prefix parameters and keeps them in mountedParams',
      () async {
        final groups = Router()
          ..get('/<group>', (RequestContext context, String group) {
            return Response(body: '$group ${context.mountedParams}');
          });
        final users = Router()..mount('/groups', groups.call);
        final app = Router()
          ..mount('/users/<user>', (RequestContext context, String user) {
            return users(context);
          });

        final reply = await send(app.call, 'GET', '/users/ada/groups/admins');

        expect(reply.body, 'admins {user: ada}');
      },
    );

    test(
      'goes on when a middleware copied the response of the mounted router',
      () async {
        final users = Router()
          ..get('/', (RequestContext context) => Response(body: 'users'));
        final posts = Router()
          ..get('/<post>', (RequestContext context, String post) {
            return Response(body: 'post $post');
          });
        Handler withHeader(Handler handler) => (context) async {
          final response = await handler(context);
          return response.copyWith(headers: {'x-users': '1'});
        };
        final app = Router()
          ..mount('/users', users.call.use(withHeader))
          ..mount('/users/posts', posts.call);

        expect((await send(app.call, 'GET', '/users/posts/9')).body, 'post 9');
        expect((await send(app.call, 'GET', '/users')).headers['x-users'], '1');
      },
    );

    test(
      'stops when a middleware answered with a response of its own',
      () async {
        final guarded = Router()
          ..get('/', (RequestContext context) => Response(body: 'inside'));
        final other = Router()
          ..get(
            '/<x>',
            (RequestContext context, String x) => Response(body: x),
          );
        Handler deny(Handler handler) =>
            (context) => Response(statusCode: 403);
        final app = Router()
          ..mount('/a', guarded.call.use(deny))
          ..mount('/a', other.call);

        expect((await send(app.call, 'GET', '/a/b')).status, 403);
      },
    );

    test('reads a parameter below a mount as the path carries it', () async {
      final files = Router()
        ..get('/<name>', (RequestContext context, String name) {
          return Response(body: name);
        });
      final app = Router()..mount('/files', files.call);

      expect((await send(app.call, 'GET', '/files/a:b')).body, 'a:b');
      expect((await send(app.call, 'GET', '/files/a%20b')).body, 'a%20b');
    });

    test('keeps the url of each mount, its query included', () async {
      final groups = Router()
        ..get('/<group>', (RequestContext context, String group) {
          return Response(body: '${context.request.url}');
        });
      final users = Router()..mount('/groups', groups.call);
      final app = Router()
        ..mount('/users/<user>', (RequestContext context, String user) {
          return users(context);
        });

      final reply = await send(app.call, 'GET', '/users/ada/groups/a?b=c');

      expect(reply.body, 'a?b=c');
    });

    test('keeps a body read above for the routes below, past shelf', () async {
      final items = Router()
        ..post('/<id>', (RequestContext context, String id) async {
          return Response(body: '$id ${await context.request.body()}');
        });
      Handler readFirst(Handler handler) => (context) async {
        await context.request.body();
        return handler(context);
      };
      final app = Router()
        ..mount(
          '/items',
          items.call.use(fromShelfMiddleware((inner) => inner)),
        );

      final reply = await send(
        app.call.use(readFirst),
        'POST',
        '/items/7',
        body: 'sent',
      );

      expect(reply.body, '7 sent');
    });

    test('hands shelf code the request as the mount left it', () async {
      final api = fromShelfHandler(
        (request) => shelf.Response.ok(
          '${request.handlerPath} ${request.url} '
          '${request.context['shelf_router/params']}',
        ),
      );
      final app = Router()
        ..mount('/api/<version>', (RequestContext context, String version) {
          return api(context);
        });

      final reply = await send(app.call, 'GET', '/api/v1/x/y?z=1');

      expect(reply.body, '/api/v1/ x/y?z=1 {version: v1, __path: x/y}');
    });

    test(
      'lets the enclosing router go on when the mounted one finds nothing',
      () async {
        final root = Router()
          ..get('/', (RequestContext context) => Response(body: 'root'));
        final items = Router()
          ..get('/', (RequestContext context) => Response(body: 'items'));
        final app = Router()
          ..mount('/', root.call)
          ..mount('/items', items.call);

        expect((await send(app.call, 'GET', '/')).body, 'root');
        expect((await send(app.call, 'GET', '/items')).body, 'items');
        expect((await send(app.call, 'GET', '/other')).body, 'Route not found');
      },
    );
  });
}
