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

Handler _answer(int status, String body) {
  return (context) => Response(statusCode: status, body: body);
}

void main() {
  group('Cascade', () {
    test('returns the first response that does not fall through', () async {
      final handler = Cascade()
          .add(_answer(404, 'none'))
          .add(_answer(405, 'wrong'))
          .add(_answer(200, 'found'))
          .add(_answer(200, 'never'))
          .handler;

      expect((await send(handler, 'GET', '/')).body, 'found');
    });

    test('returns the last response whatever its status', () async {
      final handler = Cascade()
          .add(_answer(404, 'a'))
          .add(_answer(404, 'b'))
          .handler;

      final reply = await send(handler, 'GET', '/');

      expect(reply.status, 404);
      expect(reply.body, 'b');
    });

    test('statusCodes chooses which statuses fall through', () async {
      final handler = Cascade(statusCodes: [500])
          .add(_answer(500, 'a'))
          .add(_answer(404, 'b'))
          .add(_answer(200, 'c'))
          .handler;

      expect((await send(handler, 'GET', '/')).body, 'b');
    });

    test('shouldCascade chooses which responses fall through', () async {
      final handler =
          Cascade(
                shouldCascade: (response) =>
                    response.headers.containsKey('x-skip'),
              )
              .add((context) => Response(headers: {'x-skip': '1'}, body: 'a'))
              .add(_answer(404, 'b'))
              .handler;

      expect((await send(handler, 'GET', '/')).body, 'b');
    });

    test('an empty cascade has no handler', () {
      expect(() => Cascade().handler, throwsStateError);
    });

    test('refuses statusCodes and shouldCascade together', () {
      expect(
        () => Cascade(statusCodes: [404], shouldCascade: (response) => true),
        throwsArgumentError,
      );
    });

    test('hands the body one handler read to the next, and the values '
        'provided above', () async {
      final handler = Cascade()
          .add((context) async {
            await context.request.body();
            return Response(statusCode: 404);
          })
          .add(
            (context) async => Response(
              body: '${context.read<String>()} ${await context.request.body()}',
            ),
          )
          .handler;

      final reply = await send(
        (context) => handler(context.provide<String>(() => 'provided')),
        'POST',
        '/',
        body: 'sent',
      );

      expect(reply.body, 'provided sent');
    });

    test('lets a handler keep the response of a cascade it holds', () async {
      final inner = Cascade().add(_answer(404, 'inner')).handler;
      final handler = Cascade().add(inner).add(_answer(200, 'outer')).handler;

      expect((await send(handler, 'GET', '/')).body, 'outer');
      expect((await send(inner, 'GET', '/')).body, 'inner');
    });
  });
}
