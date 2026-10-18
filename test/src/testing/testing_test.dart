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

import 'dart:io';

import 'package:scribe/scribe.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

Response _route(RequestContext context) {
  if (context.request.method != HttpMethod.get) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  return Response.json(body: {'greeting': context.read<String>()});
}

void main() {
  group('TestRequestContext', () {
    test('builds the request from its fields', () async {
      final context = TestRequestContext(
        path: '/items?x=1',
        method: HttpMethod.post,
        headers: {'x-a': 'b'},
        body: 'payload',
      ).context;

      expect(context.request.uri, Uri.parse('https://test.com/items?x=1'));
      expect(context.request.method, HttpMethod.post);
      expect(context.request.headers['x-a'], 'b');
      expect(await context.request.body(), 'payload');
    });

    test('answers param from its params, and refuses another name', () {
      final context = TestRequestContext(
        path: '/todos/7',
        params: {'id': '7'},
      ).context;

      expect(context.param('id'), '7');
      expect(() => context.param('user'), throwsStateError);
    });

    test('answers read with what was provided', () {
      final context = TestRequestContext(path: '/')..provide<String>('hi');

      expect(context.context.read<String>(), 'hi');
    });

    test('gives a route its decoded body, and a handler none', () {
      final context = TestRequestContext(path: '/')..provide<String>('hi');
      final route = context.route(42);

      expect(route.body, 42);
      expect(route.read<String>(), 'hi');
      expect(() => context.context.body, throwsStateError);
    });
  });

  group('matchers', () {
    test('match the status of a response, and say why not', () {
      expect(Response(), isOk);
      expect(Response(statusCode: 404), isNotFound);
      expect(Response(statusCode: 418), hasStatus(418));
      expect(Response(statusCode: 451), isUnavailableForLegalReasons);
      expect(Response(), isNot(isCreated));
      expect(
        isOk
            .describeMismatch(
              Response(statusCode: 500),
              StringDescription(),
              {},
              false,
            )
            .toString(),
        'status code is 500',
      );
      expect(
        isOk
            .describeMismatch('text', StringDescription(), {}, false)
            .toString(),
        'is not a Result',
      );
    });

    test('match the response of an Ok or a Failure', () {
      expect(const Ok('hi'), isOk);
      expect(const Ok(null, status: 204), isNoContent);
      expect(const Failure(Refusal.conflict('Taken.')), isConflict);
      expectBody(const Ok('hi'), 'hi');
      expectJsonBody(const Failure(Refusal.missing('Gone.')), {
        'error': {'kind': 'missing', 'message': 'Gone.'},
      });
    });

    test('name every status with its code', () {
      final named = <Matcher, int>{
        isOk: 200,
        isCreated: 201,
        isAccepted: 202,
        isNoContent: 204,
        isMovedPermanently: 301,
        isFound: 302,
        isSeeOther: 303,
        isNotModified: 304,
        isBadRequest: 400,
        isUnauthorized: 401,
        isForbidden: 403,
        isNotFound: 404,
        isMethodNotAllowed: 405,
        isNotAcceptable: 406,
        isRequestTimeout: 408,
        isConflict: 409,
        isPreconditionFailed: 412,
        isRequestEntityTooLarge: 413,
        isUnsupportedMediaType: 415,
        isRequestedRangeNotSatisfiable: 416,
        isExpectationFailed: 417,
        isFailedDependency: 424,
        isUpgradeRequired: 426,
        isPreconditionRequired: 428,
        isTooManyRequests: 429,
        isRequestHeaderFieldsTooLarge: 431,
        isUnavailableForLegalReasons: 451,
        isInternalServerError: 500,
        isNotImplemented: 501,
        isBadGateway: 502,
        isServiceUnavailable: 503,
        isGatewayTimeout: 504,
      };

      for (final MapEntry(key: matcher, value: code) in named.entries) {
        expect(Response(statusCode: code), matcher, reason: 'status $code');
        expect(
          matcher.describe(StringDescription()).toString(),
          'status code is $code',
        );
      }
    });

    test('check a text or JSON body', () {
      final context = TestRequestContext(path: '/')..provide<String>('hi');

      expectJsonBody(_route(context.context), {'greeting': 'hi'});
      expectBody(Response(body: 'plain'), 'plain');
    });

    test('check the methods a route refuses', () async {
      await expectNotAllowedMethods(
        _route,
        contextBuilder: (method) =>
            TestRequestContext(path: '/', method: method)
              ..provide<String>('hi'),
        allowedMethods: [HttpMethod.get],
      );
    });

    test('fail when a route accepts a method it should refuse', () async {
      await expectLater(
        expectNotAllowedMethods(
          _route,
          contextBuilder: (method) =>
              TestRequestContext(path: '/', method: method)
                ..provide<String>('hi'),
          allowedMethods: [HttpMethod.post],
        ),
        throwsA(
          isA<TestFailure>().having(
            (failure) => failure.message,
            'message',
            contains('GET is allowed'),
          ),
        ),
      );
    });
  });
}
