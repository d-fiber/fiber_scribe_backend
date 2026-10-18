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

import 'package:scribe/src/clients/cloud/http/renewing_value.dart';
import 'package:scribe/testing.dart';
import 'package:scribe/types.dart';
import 'package:test/test.dart';

void main() {
  late FixedClock clock;
  late List<Object> answers;
  late RenewingValue<String> token;

  setUp(() {
    clock = FixedClock(DateTime.utc(2026, 10));
    Clock.use(clock.now);
    answers = [];
    token = RenewingValue(() async {
      final answer = answers.removeAt(0);
      if (answer is Exception) throw answer;
      return (
        value: answer as String,
        expiration: clock.now().add(const Duration(hours: 1)),
      );
    }, renewal: const Duration(minutes: 5));
  });
  tearDown(Clock.reset);

  test(
    'keeps the value until the renewal window, then fetches again',
    () async {
      answers.addAll(['first', 'second']);

      expect(await token.current(), 'first');
      clock.advance(const Duration(minutes: 54));
      expect(await token.current(), 'first');
      clock.advance(const Duration(minutes: 2));
      expect(await token.current(), 'second');
    },
  );

  test('keeps a value not yet expired when its renewal fails', () async {
    answers.addAll(['first', Exception('endpoint down'), 'second']);
    await token.current();
    clock.advance(const Duration(minutes: 57));

    expect(await token.current(), 'first');
    expect(await token.current(), 'second');
  });

  test('fails once the value expired and the renewal fails', () async {
    answers.addAll(['first', Exception('endpoint down')]);
    await token.current();
    clock.advance(const Duration(hours: 1));

    await expectLater(token.current(), throwsA(isA<Exception>()));
  });
}
