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

Matcher _refusedOn(String field, String reason) => throwsA(
  isA<Object>().having(
    (error) => '$error',
    'message',
    allOf(contains(field), contains(reason)),
  ),
);

void main() {
  test('counts the length of a text in characters, not UTF-16 units', () {
    expect(pgLimitLength('émoji 🙂', 7, 'name'), 'émoji 🙂');
    expect(
      () => pgLimitLength('abcd', 3, 'code'),
      _refusedOn('code', 'at most 3 characters, not 4'),
    );
  });

  test('keeps a numeric to its digits on each side of the point', () {
    for (final value in ['12.34', '-12.3', '0012.34', '.5', '7', 'NaN']) {
      expect(pgLimitNumeric(value, 4, 2, 'price'), value);
    }
    expect(
      () => pgLimitNumeric('123.4', 4, 2, 'price'),
      _refusedOn('price', 'at most 2 digits before the point'),
    );
    expect(
      () => pgLimitNumeric('1.234', 4, 2, 'price'),
      _refusedOn('price', 'at most 2 digits after the point'),
    );
    for (final value in ['', '.', '1e3', '1,5', 'twelve']) {
      expect(
        () => pgLimitNumeric(value, 4, 2, 'price'),
        _refusedOn('price', 'is not a number'),
        reason: value,
      );
    }
  });

  test('keeps bits to 0 and 1 and to their length', () {
    expect(pgLimitBits('1010', 4, 'bits', exact: true), '1010');
    expect(pgLimitBits('10', 4, 'bits'), '10');
    expect(pgLimitBits('10', null, 'bits'), '10');
    expect(
      () => pgLimitBits('10', 4, 'bits', exact: true),
      _refusedOn('bits', 'exactly 4 bits'),
    );
    expect(
      () => pgLimitBits('10101', 4, 'bits'),
      _refusedOn('bits', 'at most 4 bits'),
    );
    expect(
      () => pgLimitBits('102', null, 'bits'),
      _refusedOn('bits', '0 and 1'),
    );
  });

  test('keeps an integer to its column', () {
    expect(pgLimitInt(32767, 16, 'small'), 32767);
    expect(pgLimitInt(-32768, 16, 'small'), -32768);
    expect(() => pgLimitInt(32768, 16, 'small'), _refusedOn('small', '32767'));
    expect(
      () => pgLimitInt(1 << 31, 32, 'count'),
      _refusedOn('count', '2147483647'),
    );
  });

  test('checks the typed rule of a column before it is sent', () {
    expect(pgCheckRange(5, 0, 10, 'total'), 5);
    expect(
      () => pgCheckRange(-1, 0, null, 'total'),
      _refusedOn('total', 'is at least 0'),
    );
    expect(
      () => pgCheckRange(11, null, 10, 'total'),
      _refusedOn('total', 'is at most 10'),
    );
    expect(pgCheckOneOf('card', ['card', 'cash'], 'method'), 'card');
    expect(
      () => pgCheckOneOf('gold', ['card', 'cash'], 'method'),
      _refusedOn('method', 'is one of card, cash'),
    );
    expect(
      () => pgCheckNotBlank('  ', 'name'),
      _refusedOn('name', 'is not blank'),
    );
    expect(
      pgCheckLength('héllo', 2, 5, 'code'),
      'héllo',
      reason: 'counted in characters',
    );
    expect(
      () => pgCheckLength('a', 2, 5, 'code'),
      _refusedOn('code', 'holds 2 to 5 characters'),
    );
    expect(pgCheckMatches('card_1', r'^card_[0-9]+$', 'cardId'), 'card_1');
    expect(
      () => pgCheckMatches('visa', r'^card_[0-9]+$', 'cardId'),
      _refusedOn('cardId', r'matches ^card_[0-9]+$'),
    );
  });
}
