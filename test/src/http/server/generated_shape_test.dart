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
import 'package:test/test.dart';

import '../../support/serving.dart';

Middleware _header(String name) {
  return (handler) => (context) async {
    final response = await handler(context);
    return response.copyWith(headers: {name: '1'});
  };
}

Handler _buildRootHandler() {
  final pipeline = const Pipeline().addMiddleware(_header('x-global'));
  final router = Router()
    ..mount('/', (RequestContext context) => _buildHandler()(context))
    ..mount('/files', (RequestContext context) => _buildFilesHandler()(context))
    ..mount(
      '/<user>',
      (RequestContext context, String user) => _buildUserHandler(user)(context),
    );
  return pipeline.addHandler(router.call);
}

Handler _buildHandler() {
  final router = Router()
    ..all('/', (RequestContext context) => Response(body: 'index'))
    ..all('/about', (RequestContext context) => Response(body: 'about'));
  return const Pipeline().addHandler(router.call);
}

Handler _buildFilesHandler() {
  final router = Router()
    ..all('/readme', (RequestContext context) => Response(body: 'readme'))
    ..mount(
      '/',
      (RequestContext context) =>
          Response(body: 'rest ${context.request.url.path}'),
    );
  return const Pipeline().addHandler(router.call);
}

Handler _buildUserHandler(String user) {
  final pipeline = const Pipeline().addMiddleware(_header('x-user'));
  final router = Router()
    ..all('/<id>', (RequestContext context, String id) {
      return Response(body: '$user/$id');
    });
  return pipeline.addHandler(router.call);
}

void main() {
  group('the shape of the server scribe generates', () {
    final handler = Cascade()
        .add((context) => Response(statusCode: 404))
        .add(_buildRootHandler())
        .handler;

    test('answers the routes of the root directory', () async {
      final index = await send(handler, 'GET', '/');
      final about = await send(handler, 'POST', '/about');

      expect(index.body, 'index');
      expect(index.headers['x-global'], '1');
      expect(about.body, 'about');
    });

    test('answers a mounted handler with the rest of the path', () async {
      expect((await send(handler, 'GET', '/files/readme')).body, 'readme');
      expect(
        (await send(handler, 'GET', '/files/a/b.txt')).body,
        'rest a/b.txt',
      );
    });

    test('passes directory and file parameters to a nested route', () async {
      final reply = await send(handler, 'GET', '/ada/42');

      expect(reply.body, 'ada/42');
      expect(reply.headers['x-user'], '1');
      expect(reply.headers['x-global'], '1');
    });

    test('answers Route not found when no directory has the path', () async {
      final reply = await send(handler, 'GET', '/ada/42/more');

      expect(reply.status, 404);
      expect(reply.body, 'Route not found');
    });
  });
}
