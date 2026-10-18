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

final class _Text extends Get<void> {
  _Text(this.text);

  final String Function(RequestContext<void> context) text;

  @override
  Result<String> call(RequestContext<void> context) => Ok(text(context));
}

Endpoints _answering(String Function(RequestContext<void> context) text) =>
    Endpoints([_Text(text)]);

List<ScribeRoute> _buildRoutes() {
  final global = _header('x-global');
  final user = _header('x-user');
  final index = _answering((context) => 'index');
  final about = _answering((context) => 'about');
  final files = _answering((context) => 'files ${context.request.url}');
  final readme = _answering((context) => 'readme');
  final post = _answering(
    (context) => '${context.param('user')}/${context.param('id')}',
  );
  return [
    ScribeRoute(
      '/<user>/<id>',
      post,
      folder: '/<user>',
      middleware: [global, user],
    ),
    ScribeRoute('/files/', files, folder: '/files', middleware: [global]),
    ScribeRoute(
      '/files/readme',
      readme,
      folder: '/files',
      middleware: [global],
    ),
    ScribeRoute('/about', about, middleware: [global]),
    ScribeRoute('/files', files, folder: '/files', middleware: [global]),
    ScribeRoute('/', index, middleware: [global]),
  ];
}

void main() {
  group('the shape of the server scribe generates', () {
    final handler = Cascade()
        .add((context) => Response(statusCode: 404))
        .add(RouteTable(_buildRoutes()).call)
        .handler;

    test('answers the routes of the root directory', () async {
      final index = await send(handler, 'GET', '/');
      final about = await send(handler, 'GET', '/about');

      expect(index.body, 'index');
      expect(index.headers['x-global'], '1');
      expect(about.body, 'about');
    });

    test('answers the index of a folder with and without its slash', () async {
      expect((await send(handler, 'GET', '/files')).body, 'files ');
      expect((await send(handler, 'GET', '/files/')).body, 'files ');
      expect((await send(handler, 'GET', '/files/readme')).body, 'readme');
    });

    test('passes directory and file parameters to a nested route', () async {
      final reply = await send(handler, 'GET', '/ada/42');

      expect(reply.body, 'ada/42');
      expect(reply.headers['x-user'], '1');
      expect(reply.headers['x-global'], '1');
    });

    test('answers Route not found, past every middleware, when no route has '
        'the path', () async {
      final reply = await send(handler, 'GET', '/ada/42/more');

      expect(reply.status, 404);
      expect(reply.body, 'Route not found');
      expect(reply.headers['x-global'], isNull);
    });
  });
}
