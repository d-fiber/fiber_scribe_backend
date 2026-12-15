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

final _uri = Uri.parse('http://localhost/items?full=true');

void main() {
  group('Request', () {
    test('each named constructor sets its method', () {
      expect(Request.get(_uri).method, HttpMethod.get);
      expect(Request.post(_uri).method, HttpMethod.post);
      expect(Request.put(_uri).method, HttpMethod.put);
      expect(Request.patch(_uri).method, HttpMethod.patch);
      expect(Request.delete(_uri).method, HttpMethod.delete);
      expect(Request('OPTIONS', _uri).method, HttpMethod.options);
    });

    test('method throws for a method outside HttpMethod', () {
      expect(
        () => Request('TRACE', _uri).method,
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'message',
            contains('Unsupported HTTP method: TRACE.'),
          ),
        ),
      );
    });

    test('url is relative to the handler, uri is whole', () {
      final request = Request.get(_uri);

      expect(request.url, Uri.parse('items?full=true'));
      expect(request.uri, _uri);
      expect(request.copyWith(path: 'items').url, Uri.parse('?full=true'));
    });

    test('headers are case-insensitive', () {
      final request = Request.get(_uri, headers: {'X-Trace': 'abc'});

      expect(request.headers['x-trace'], 'abc');
    });

    test('params are empty outside a router', () {
      expect(Request.get(_uri).params, isEmpty);
    });

    test(
      'body can be read many times, at once or one after the other',
      () async {
        final request = Request.post(_uri, body: 'hello');

        expect(await Future.wait([request.body(), request.body()]), [
          'hello',
          'hello',
        ]);
        expect(await request.body(), 'hello');
      },
    );

    test('a body that fails to read fails every read', () async {
      final request = Request.post(
        _uri,
        body: Stream<List<int>>.error(StateError('broken')),
      );

      await expectLater(request.body(), throwsStateError);
      await expectLater(request.body(), throwsStateError);
    });

    test('json decodes the body', () async {
      expect(await Request.post(_uri, body: '{"a":[1,true]}').json(), {
        'a': [1, true],
      });
      expect(await Request.post(_uri, body: '"text"').json(), 'text');
      await expectLater(Request.post(_uri).json(), throwsFormatException);
    });

    test(
      'json can be indexed directly, without a cast',
      () async {
        final request = Request.post(_uri, body: '{"name":"pen"}');

        // ignore: avoid_dynamic_calls
        expect((await request.json())['name'], 'pen');
      },
    );

    test('bytes streams the body', () async {
      final request = Request.post(_uri, body: [104, 105]);

      expect(await request.bytes().expand((chunk) => chunk).toList(), [
        104,
        105,
      ]);
    });

    test('formData parses a URL-encoded body', () async {
      final request = Request.post(
        _uri,
        headers: {'content-type': 'application/x-www-form-urlencoded'},
        body: 'name=pen&count=2',
      );

      expect((await request.formData()).fields, {'name': 'pen', 'count': '2'});
    });

    test('copyWith replaces headers and body', () async {
      final request = Request.post(_uri, headers: {'a': '1'}, body: 'old');

      final copy = request.copyWith(
        headers: {'b': '2'},
        body: utf8.encode('new'),
      );

      expect(copy.headers['a'], '1');
      expect(copy.headers['b'], '2');
      expect(await copy.body(), 'new');
    });

    test('a copy with another body forgets the body read before', () async {
      final request = Request.post(_uri, body: 'old');
      await request.body();

      expect(await request.copyWith(body: 'new').body(), 'new');
      expect(await request.copyWith(headers: {'a': '1'}).body(), 'old');
    });

    test('connectionInfo throws on a request no server received', () {
      expect(() => Request.get(_uri).connectionInfo, throwsA(isA<TypeError>()));
    });
  });
}
