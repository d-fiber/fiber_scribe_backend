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

String _key(int byte, [int length = 32]) => base64.encode(List.filled(length, byte));

void main() {
  setUp(() => ColumnKeys.use('k1:${_key(1)}'));
  tearDown(ColumnKeys.reset);

  test('reads back what it encrypts, never the same text twice', () {
    final first = pgEncrypt('secret', 'orders.token');
    final second = pgEncrypt('secret', 'orders.token');
    expect(first, isNot(second));
    expect(pgDecrypt(first, 'orders.token'), 'secret');
  });

  for (final (label, stored, hidden) in [
    ('a plain text', 'planted by hand', 'planted by hand'),
    ('an empty text', '', null),
    ('a prefix alone', 'fiber1.', null),
    ('a key without a body', 'fiber1.k1.', null),
    ('a body too short for its nonce', 'fiber1.k1.AAAA', null),
    ('a body that is not base64', 'fiber1.k1.not base64!', 'not base64'),
    (
      'a key named by a planted text',
      'fiber1.sk_live_planted_token.AAAA',
      'sk_live_planted_token',
    ),
  ]) {
    test('refuses $label, without naming it', () {
      expect(
        () => pgDecrypt(stored, 'orders.token'),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('orders.token'),
              hidden == null ? anything : isNot(contains(hidden)),
            ),
          ),
        ),
        reason: label,
      );
    });
  }

  test('refuses a value moved into another column', () {
    final stored = pgEncrypt('secret', 'orders.token');
    expect(() => pgDecrypt(stored, 'accounts.token'), throwsStateError);
  });

  test(
    'refuses to encrypt without a key, and to decrypt with an unknown one',
    () {
      final stored = pgEncrypt('secret', 'orders.token');
      ColumnKeys.use('k2:${_key(2)}');
      expect(() => pgDecrypt(stored, 'orders.token'), throwsStateError);
      ColumnKeys.reset();
      expect(() => pgEncrypt('secret', 'orders.token'), throwsStateError);
    },
  );

  for (final (label, spec) in [
    ('an entry without an identifier', _key(1)),
    ('a key that is not base64', 'k1:not base64!'),
    ('a key of 16 bytes', 'k1:${_key(1, 16)}'),
    ('a key given twice', 'k1:${_key(1)},k1:${_key(2)}'),
  ]) {
    test('refuses $label', () {
      expect(
        () => ColumnKeys.use(spec),
        throwsA(isA<ConfigurationError>()),
        reason: label,
      );
    });
  }
}
