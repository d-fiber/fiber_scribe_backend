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
import 'package:fiber_scribe_backend/src/http/auth/credentials.dart';
import 'package:test/test.dart';

Request _request(Map<String, String> headers) {
  return Request.get(Uri.parse('http://localhost/'), headers: headers);
}

String _basic(String credentials) {
  return 'Basic ${base64Encode(utf8.encode(credentials))}';
}

void main() {
  group('BasicCredentials.of', () {
    test('splits at the first colon only', () {
      final credentials = BasicCredentials.of(
        _request({'Authorization': _basic('ada:p:w')}),
      );

      expect(credentials?.username, 'ada');
      expect(credentials?.password, 'p:w');
    });

    test('decodes UTF-8', () {
      final credentials = BasicCredentials.of(
        _request({'Authorization': _basic('zoé:mötdepasse')}),
      );

      expect(credentials?.username, 'zoé');
      expect(credentials?.password, 'mötdepasse');
    });

    test(
      'is null without a header, another scheme, bad base64 or no colon',
      () {
        for (final headers in [
          <String, String>{},
          {'Authorization': 'Bearer abc'},
          {'Authorization': 'Basic %%%'},
          {'Authorization': _basic('nocolon')},
          {'Authorization': 'Basic'},
        ]) {
          expect(
            BasicCredentials.of(_request(headers)),
            isNull,
            reason: '$headers',
          );
        }
      },
    );
  });

  group('BearerToken.of', () {
    test('reads the token of a Bearer header, and nothing else', () {
      expect(
        BearerToken.of(_request({'Authorization': 'Bearer abc'}))?.token,
        'abc',
      );
      expect(BearerToken.of(_request({'Authorization': 'Basic abc'})), isNull);
      expect(BearerToken.of(_request({})), isNull);
    });
  });

  group('RequestCookies.of', () {
    test('keeps = signs in values and skips pieces without a name', () {
      final cookies = RequestCookies.of(
        _request({'Cookie': 'name=ada; session=a=b; broken; =x'}),
      );

      expect(cookies?.cookies, {'name': 'ada', 'session': 'a=b'});
    });

    test('is null without a Cookie header', () {
      expect(RequestCookies.of(_request({})), isNull);
    });

    test('splits at every semicolon, with or without a space', () {
      final cookies = RequestCookies.of(
        _request({'Cookie': 'a=1;b=2 ;  c=3;;d='}),
      );

      expect(cookies?.cookies, {'a': '1', 'b': '2', 'c': '3', 'd': ''});
    });

    test('drops the quotes around a value', () {
      final cookies = RequestCookies.of(_request({'Cookie': 'a="1 2"; b="'}));

      expect(cookies?.cookies, {'a': '1 2', 'b': '"'});
    });

    test('keeps the first of two cookies of the same name', () {
      final cookies = RequestCookies.of(
        _request({'Cookie': 'session=mine; session=tossed'}),
      );

      expect(cookies?.cookies, {'session': 'mine'});
    });

    test('skips a name that is not a token and a value with a control '
        'character', () {
      final cookies = RequestCookies.of(
        _request({'Cookie': 'a b=1; c,d=2; e=\u{1}; f=ok; g(h)=3'}),
      );

      expect(cookies?.cookies, {'f': 'ok'});
    });

    test('is null when no cookie reads', () {
      expect(RequestCookies.of(_request({'Cookie': 'broken; =x'})), isNull);
      expect(RequestCookies.of(_request({'Cookie': ''})), isNull);
    });
  });
}
