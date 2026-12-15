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

Matcher _configurationError(Object message) => throwsA(
  isA<ConfigurationError>().having((e) => e.message, 'message', message),
);

void main() {
  group('Environment.get', () {
    final env = Environment({
      'NAME': '  scribe  ',
      'BLANK': '   ',
      'COUNT': '12',
      'RATIO': '0.5',
      'WRONG': 'twelve',
      'FLAG': 'TRUE',
      'HOSTS': 'a, b,,c ',
      'URL': 'valkey://localhost:6379',
      'PATH_ONLY': '/no/scheme',
    });

    test('reads a required String, trimmed', () {
      expect(env.get<String>('NAME'), 'scribe');
    });

    test('refuses a required variable that is unset or blank, naming it', () {
      expect(
        () => env.get<String>('BLANK'),
        _configurationError(contains('BLANK is required')),
      );
      expect(
        () => env.get<int>('ABSENT'),
        _configurationError(contains('ABSENT')),
      );
    });

    test('gives the fallback, or null for a nullable type', () {
      expect(env.get<String>('ABSENT', fallback: 'x'), 'x');
      expect(env.get<String?>('ABSENT'), isNull);
      expect(env.get<String?>('BLANK', fallback: 'y'), 'y');
      expect(env.get<int>('ABSENT', fallback: 3), 3);
    });

    test('reads numbers, and refuses one that is not without its value', () {
      expect(env.get<int>('COUNT'), 12);
      expect(env.get<int?>('COUNT'), 12);
      expect(env.get<double>('RATIO'), 0.5);
      expect(
        () => env.get<int>('WRONG'),
        _configurationError(isNot(contains('twelve'))),
      );
    });

    test('reads booleans, lists and addresses', () {
      expect(env.get<bool>('FLAG'), isTrue);
      expect(env.get<bool>('ABSENT', fallback: false), isFalse);
      expect(() => env.get<bool>('NAME'), throwsA(isA<ConfigurationError>()));
      expect(env.get<List<String>>('HOSTS'), ['a', 'b', 'c']);
      expect(env.get<List<String>>('ABSENT', fallback: const []), isEmpty);
      expect(env.get<Uri>('URL').scheme, 'valkey');
      expect(
        () => env.get<Uri>('PATH_ONLY'),
        throwsA(isA<ConfigurationError>()),
      );
    });

    test('refuses a type it cannot read', () {
      expect(() => env.get<DateTime>('NAME'), throwsArgumentError);
    });
  });

  group('Environment', () {
    test('lets the process override the file', () {
      final withFile = Environment.withFile({
        'HOME': 'from the file',
        'ONLY_FILE': 'x',
      });

      expect(withFile.get<String>('ONLY_FILE'), 'x');
      expect(withFile.get<String>('HOME'), isNot('from the file'));
    });

    test('is current once set', () {
      Environment.current = Environment({'NAME': 'scribe'});

      expect(Environment.current.get<String>('NAME'), 'scribe');
    });
  });

  test('looks up a variable of the open environment, null when unset', () {
    expect(Environment.lookup<int>('LOOKUP_PORT'), isNull);

    Environment.current = Environment({'LOOKUP_PORT': '8080'});

    expect(Environment.lookup<int>('LOOKUP_PORT'), 8080);
    expect(Environment.lookup<String>('LOOKUP_UNSET'), isNull);
  });
}
