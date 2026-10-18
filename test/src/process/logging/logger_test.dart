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

import 'package:scribe/process.dart';
import 'package:scribe/types.dart';
import 'package:test/test.dart';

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
