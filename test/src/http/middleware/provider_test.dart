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
import '../rate_limit/same_name/first.dart' as first;
import '../rate_limit/same_name/second.dart' as second;

Middleware _tag(String tag) {
  return (handler) => (context) async {
    final response = await handler(context);
    return response.copyWith(body: '$tag(${await response.body()})');
  };
}

void main() {
  group('provider and RequestContext.read', () {
    test('a provided value reaches the handler below', () async {
      Response handler(RequestContext context) {
        return Response(
          body: '${context.read<String>()} ${context.read<int>()}',
        );
      }

      final wrapped = handler.use(provider<int>((context) => 42)).use(provider<String>((context) => 'answer'));

      expect((await send(wrapped, 'GET', '/')).body, 'answer 42');
    });

    test('a value provided again hides the earlier one below it', () async {
      Response handler(RequestContext context) => Response(body: context.read<String>());

      final wrapped = handler.use(provider<String>((context) => 'inner')).use(provider<String>((context) => 'outer'));

      expect((await send(wrapped, 'GET', '/')).body, 'inner');
    });

    test('create runs at each read and never when nothing reads', () async {
      var built = 0;
      Response handler(RequestContext context) {
        context
          ..read<Object>()
          ..read<Object>();
        return Response();
      }

      await send(
        handler.use(provider<Object>((context) => built++)),
        'GET',
        '/',
      );
      await send(
        ((RequestContext context) => Response()).use(
          provider<Object>((context) => built += 100),
        ),
        'GET',
        '/',
      );

      expect(built, 2);
    });

    test('two types of the same name from two libraries stay apart', () async {
      Response handler(RequestContext context) {
        return Response(
          body:
              '${context.read<first.Token>().origin} '
              '${context.read<second.Token>().origin}',
        );
      }

      final wrapped = handler
          .use(provider<first.Token>((context) => const first.Token('first')))
          .use(
            provider<second.Token>((context) => const second.Token('second')),
          );

      expect((await send(wrapped, 'GET', '/')).body, 'first second');
    });

    test('a provided value crosses a middleware and a handler tried second', () async {
      Response handler(RequestContext context) {
        return Response(body: context.read<String>());
      }

      final inner = handler.use(
        (inner) =>
            (context) => inner(context),
      );
      final table = RouteTable(const []);
      Future<Response> tryingTwo(RequestContext context) async {
        final first = await table.call(context);
        return first.statusCode == 404 ? inner(context) : first;
      }

      final wrapped = tryingTwo.use(provider<String>((context) => 'kept'));

      expect((await send(wrapped, 'GET', '/')).body, 'kept');
    });

    test(
      'reading a value no middleware provided throws a StateError',
      () async {
        Object? error;
        Response handler(RequestContext context) {
          try {
            context.read<Duration>();
          } on Object catch (caught) {
            error = caught;
          }
          return Response();
        }

        await send(handler, 'GET', '/');

        expect(
          error,
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('provider<Duration>((context) => Duration())'),
          ),
        );
      },
    );
  });

  group('HandlerUse and Pipeline', () {
    test('use wraps from the inside out', () async {
      Response handler(RequestContext context) => Response(body: 'h');

      final wrapped = handler.use(_tag('a')).use(_tag('b'));

      expect((await send(wrapped, 'GET', '/')).body, 'b(a(h))');
    });

    test(
      'a pipeline runs its middleware in the order they were added',
      () async {
        final handler = const Pipeline()
            .addMiddleware(_tag('first'))
            .addMiddleware(_tag('second'))
            .addHandler((context) => Response(body: 'h'));

        expect((await send(handler, 'GET', '/')).body, 'first(second(h))');
      },
    );

    test('an empty pipeline leaves the handler as it is', () async {
      final handler = const Pipeline().addHandler(
        (context) => Response(body: 'h'),
      );

      expect((await send(handler, 'GET', '/')).body, 'h');
    });

    test(
      'a middleware that reads the body leaves it for the handler',
      () async {
        Handler logBody(Handler handler) => (context) async {
          await context.request.body();
          return handler(context.provide<String>(() => 'seen'));
        };
        Future<Response> handler(RequestContext context) async {
          return Response(
            body: '${context.read<String>()} ${await context.request.body()}',
          );
        }

        final reply = await send(
          handler.use(logBody),
          'POST',
          '/',
          body: 'data',
        );

        expect(reply.body, 'seen data');
      },
    );
  });
}
