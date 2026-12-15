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

import 'package:fiber_scribe_backend/process.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

final class _Target {
  const _Target();

  @override
  String toString() => 'https://hooks.example/cb?token=abc123&page=2';
}

final class _Unprintable implements Exception {
  const _Unprintable();

  @override
  String toString() => throw StateError('no text for this error');
}

final class _UnprintableTrace implements StackTrace {
  const _UnprintableTrace();

  @override
  String toString() => throw StateError('no text for this trace');
}

void main() {
  late List<String> lines;

  setUp(() {
    lines = [];
    Logger.configure(sink: lines.add);
  });

  tearDown(Logger.reset);

  test('writes one JSON object per line by default', () {
    const Logger('test:log').info('hello', fields: {'count': 2});

    final entry = jsonDecode(lines.single) as Map<String, Object?>;
    expect(entry['severity'], 'INFO');
    expect(entry['scope'], 'test:log');
    expect(entry['message'], 'hello');
    expect(entry['count'], 2);
  });

  test('masks the secrets a value that JSON cannot hold quotes in its '
      'text', () {
    for (final format in LogFormat.values) {
      lines.clear();
      Logger.configure(format: format);

      const Logger('test:log').warning(
        'call failed',
        fields: {
          'url': Uri.parse('postgres://app:hunter2@db/x'),
          'targets': {const _Target()},
          'by_id': {1: 'Bearer abc123'},
          'count': 2,
          'ok': true,
        },
      );

      final line = lines.single;
      expect(line, isNot(contains('hunter2')), reason: '$format');
      expect(line, isNot(contains('abc123')), reason: '$format');
      expect(line, contains('postgres://[redacted]@db/x'), reason: '$format');
      expect(line, contains('page=2'), reason: '$format');
    }
    Logger.configure(format: LogFormat.json);
    const Logger('test:log').info('kept', fields: {'count': 2, 'ok': true});
    final entry = jsonDecode(lines.last) as Map<String, Object?>;
    expect((entry['count'], entry['ok']), (2, true));
  });

  test(
    'writes the type of an error, a trace or a field whose text throws',
    () {
      for (final format in LogFormat.values) {
        lines.clear();
        Logger.configure(format: format);

        const Logger('test:log').error(
          'job failed',
          fields: {
            'value': const _Unprintable(),
            'nested': {
              2: [const _Unprintable()],
            },
          },
          error: const _Unprintable(),
          stackTrace: const _UnprintableTrace(),
        );

        final line = lines.single;
        expect(line, contains('_Unprintable'), reason: '$format');
        expect(line, contains('_UnprintableTrace'), reason: '$format');
        expect(line, isNot(contains('no text')), reason: '$format');
      }
    },
  );

  test('writes text lines when LOG_FORMAT is text, in any case', () {
    Logger.configureFrom(Environment({'LOG_FORMAT': 'Text'}));

    const Logger('test:log').warning('slow', fields: {'ms': 40});

    expect(lines.single, 'WARNING [test:log] slow ms=40');
  });

  test('drops the lines under LOG_LEVEL', () {
    Logger.configureFrom(Environment({'LOG_LEVEL': 'WARNING'}));

    const Logger('test:log')
      ..info('quiet')
      ..error('loud');

    expect(lines, hasLength(1));
    expect(lines.single, contains('loud'));
  });

  test('refuses a LOG_FORMAT or a LOG_LEVEL it does not know', () {
    expect(
      () => Logger.configureFrom(Environment({'LOG_FORMAT': 'xml'})),
      throwsA(isA<ConfigurationError>()),
    );
    expect(
      () => Logger.configureFrom(Environment({'LOG_LEVEL': 'loud'})),
      throwsA(isA<ConfigurationError>()),
    );
  });
}
