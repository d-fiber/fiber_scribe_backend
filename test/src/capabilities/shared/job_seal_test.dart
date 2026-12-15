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
import 'package:fiber_scribe_backend/src/capabilities/shared/job_seal.dart';
import 'package:test/test.dart';

String _key(int byte) => base64.encode(List.filled(32, byte));

void main() {
  const code = 'Your code is 482913';

  test('seals a text that only its purpose opens', () {
    final seal = JobSeal.parse('k1:${_key(1)}');
    final sealed = seal.seal(code, 'sms');

    expect(sealed, startsWith('k1.'));
    expect(sealed, isNot(contains('482913')));
    expect(seal.open(sealed, 'sms'), code);
    expect(() => seal.open(sealed, 'mail'), throwsFormatException);
  });

  test('seals the same text differently each time', () {
    final seal = JobSeal.parse('k1:${_key(1)}');

    expect(seal.seal(code, 'sms'), isNot(seal.seal(code, 'sms')));
  });

  test('refuses a sealed text altered by one bit', () {
    final seal = JobSeal.parse('k1:${_key(1)}');
    final bytes = base64Url.decode(seal.seal(code, 'sms').substring(3));
    bytes[20] ^= 1;

    expect(
      () => seal.open('k1.${base64Url.encode(bytes)}', 'sms'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'A job of sms does not open.',
        ),
      ),
    );
  });

  test('opens with every key and seals with the first, after a rotation', () {
    final before = JobSeal.parse('k1:${_key(1)}');
    final after = JobSeal.parse('k2:${_key(2)},k1:${_key(1)}');
    final old = before.seal(code, 'sms');

    expect(after.open(old, 'sms'), code);
    expect(after.seal(code, 'sms'), startsWith('k2.'));
    expect(
      () => before.open(after.seal(code, 'sms'), 'sms'),
      throwsA(isA<UnknownSealKey>()),
    );
  });

  test('derives its key rather than using the key of the columns', () {
    final seal = JobSeal.parse('k1:${_key(1)}');
    ColumnKeys.use('k1:${_key(1)}');
    addTearDown(ColumnKeys.reset);
    final column = pgEncrypt(code, 'sms');

    expect(
      () => seal.open(column.substring('fiber1.'.length), 'sms'),
      throwsFormatException,
    );
  });

  test('refuses a sealed text from a key it does not hold apart', () {
    expect(
      () => JobSeal.parse(
        'k1:${_key(1)}',
      ).open(JobSeal.parse('k2:${_key(2)}').seal(code, 'sms'), 'sms'),
      throwsA(isA<UnknownSealKey>()),
    );
    expect(
      () => JobSeal.parse(
        'k1:${_key(1)}',
      ).openJson(JobSeal.parse('k2:${_key(2)}').sealJson({}, 'sms'), 'sms'),
      throwsA(isA<UnknownSealKey>()),
    );
  });

  test('refuses malformed keys, naming DATABASE_ENCRYPTION_KEYS', () {
    for (final spec in [
      '',
      'k1',
      'k1:not base64!',
      'k1:${base64.encode(List.filled(16, 1))}',
      'k1:${_key(1)},k1:${_key(2)}',
      'a key:${_key(1)}',
    ]) {
      expect(
        () => JobSeal.parse(spec),
        throwsA(
          isA<ConfigurationError>().having(
            (error) => error.message,
            'message',
            contains('DATABASE_ENCRYPTION_KEYS'),
          ),
        ),
        reason: spec,
      );
    }
  });

  test('refuses to read its keys from an environment without them', () {
    expect(
      JobSeal.fromEnvironment,
      throwsA(
        isA<ConfigurationError>().having(
          (error) => error.message,
          'message',
          contains('DATABASE_ENCRYPTION_KEYS is required'),
        ),
      ),
    );
  });
}
