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

import 'package:scribe/src/capabilities/primitives/cron/run/cron_retry.dart';
import 'package:test/test.dart';

void main() {
  final failedAt = DateTime.utc(2026, 10, 1, 9);
  final nextOccurrence = DateTime.utc(2026, 10, 1, 10);

  test('doubles the wait from ten seconds up to five minutes', () {
    final policy = CronRetry(10);
    expect(
      [
        for (var attempt = 1; attempt <= 7; attempt++)
          policy.delayAfter(attempt),
      ],
      const [
        Duration(seconds: 10),
        Duration(seconds: 20),
        Duration(seconds: 40),
        Duration(seconds: 80),
        Duration(seconds: 160),
        Duration(minutes: 5),
        Duration(minutes: 5),
      ],
    );
  });

  test('plans a retry while one is left and before the next occurrence', () {
    final policy = CronRetry(2);
    expect(
      policy.retryAt(1, failedAt, nextOccurrence),
      failedAt.add(CronRetry.firstDelay),
    );
    expect(policy.retryAt(3, failedAt, nextOccurrence), isNull);
    expect(
      policy.retryAt(1, failedAt, failedAt.add(const Duration(seconds: 10))),
      isNull,
      reason:
          'a retry at the instant of the next occurrence would run beside it',
    );
  });

  test('refuses a number of retries outside 1 to 10', () {
    expect(() => CronRetry(0), throwsArgumentError);
    expect(() => CronRetry(11), throwsArgumentError);
  });
}
