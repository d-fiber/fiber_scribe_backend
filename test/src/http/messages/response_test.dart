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

void main() {
  group('Failure', () {
    test('carries the wait of its refusal in whole seconds, rounded up', () {
      final response = const Failure(
        Refusal.unavailable(
          'Try again later.',
          retryAfter: Duration(milliseconds: 1500),
        ),
      ).toResponse();

      expect(response.statusCode, 503);
      expect(response.headers['retry-after'], '2');
    });

    test('carries no Retry-After when its refusal gives no wait', () {
      final response = const Failure(
        Refusal.tooManyRequests('Too many calls.'),
      ).toResponse();

      expect(response.statusCode, 429);
      expect(response.headers.containsKey('retry-after'), isFalse);
    });
  });

  group('Response', () {
    test('defaults to 200 with no body', () async {
      final response = Response();

      expect(response.statusCode, 200);
      expect(await response.body(), isEmpty);
    });

    test('carries its status, text body and headers', () async {
      final response = Response(
        statusCode: 201,
        body: 'made',
        headers: {
          'X-Id': '1',
          'Set-Cookie': ['a=1', 'b=2'],
        },
      );

      expect(response.statusCode, 201);
      expect(await response.body(), 'made');
      expect(response.headers['x-id'], '1');
      expect(response.headers['set-cookie'], 'a=1,b=2');
    });

    test('body can be read many times', () async {
      final response = Response(body: 'once');

      expect(await Future.wait([response.body(), response.body()]), [
        'once',
        'once',
      ]);
      expect(await response.body(), 'once');
    });

    test('json encodes the body and sets the content type', () async {
      final response = Response.json(statusCode: 202, body: [1, 'a']);

      expect(response.statusCode, 202);
      expect(await response.body(), '[1,"a"]');
      expect(response.headers['content-type'], ContentType.json.value);
      expect(await response.json(), [1, 'a']);
    });

    test(
      'json can be indexed directly, without a cast',
      () async {
        // ignore: avoid_dynamic_calls
        expect((await Response.json(body: {'id': 1}).json())['id'], 1);
      },
    );

    test('json writes the bytes of jsonEncode, with their length', () async {
      const body = {
        'text': 'é€😀 "\\\n',
        'zero': -0.0,
        'big': 1e300,
        'none': null,
        'list': [1, true, 'x'],
      };
      final response = Response.json(body: body);
      final headers = response.headers;
      final bytes = <int>[];
      await response.bytes().forEach(bytes.addAll);

      expect(bytes, utf8.encode(jsonEncode(body)));
      expect(headers['content-length'], '${bytes.length}');
      expect(headers['content-type'], ContentType.json.value);
    });

    test('json defaults to an empty object, and null sends no body', () async {
      expect(await Response.json().body(), '{}');
      expect(await Response.json(body: null).body(), isEmpty);
    });

    test('json keeps a content type the headers set, whatever its case', () {
      for (final name in ['content-type', 'Content-Type']) {
        final response = Response.json(headers: {name: ContentType.html.value});

        expect(
          response.headers['content-type'],
          ContentType.html.value,
          reason: 'for $name',
        );
      }
    });

    test('bytes and stream carry their bytes', () async {
      expect(await Response.bytes(body: [111, 107]).body(), 'ok');
      expect(
        await Response.stream(
          body: Stream.fromIterable([
            [111],
            [107],
          ]),
        ).body(),
        'ok',
      );
    });

    test('stream asks the server not to buffer only when told to', () {
      expect(
        Response.stream(body: const Stream.empty()).context,
        isNot(contains(Response.shelfBufferOutputContextKey)),
      );
      expect(
        Response.stream(
          body: const Stream.empty(),
          bufferOutput: false,
        ).context[Response.shelfBufferOutputContextKey],
        false,
      );
    });

    test('movedPermanently answers 301 with the location', () async {
      final response = Response.movedPermanently(
        location: '/new',
        body: 'moved',
        headers: {'x-a': 'b'},
      );

      expect(response.statusCode, 301);
      expect(response.headers['location'], '/new');
      expect(response.headers['x-a'], 'b');
      expect(await response.body(), 'moved');
    });

    test('copyWith replaces headers and body', () async {
      final copy = Response(
        body: 'old',
        headers: {'a': '1'},
      ).copyWith(headers: {'a': null, 'b': '2'}, body: 'new');

      expect(copy.headers.containsKey('a'), isFalse);
      expect(copy.headers['b'], '2');
      expect(await copy.body(), 'new');
    });

    test('a copy with another body forgets the body read before', () async {
      final response = Response(body: 'old');
      await response.body();

      expect(await response.copyWith(body: 'new').body(), 'new');
      expect(await response.copyWith(headers: {'a': '1'}).body(), 'old');
    });

    test('formData parses a form body', () async {
      final response = Response(
        body: 'a=1',
        headers: {'content-type': 'application/x-www-form-urlencoded'},
      );

      expect((await response.formData()).fields, {'a': '1'});
    });
  });
}
