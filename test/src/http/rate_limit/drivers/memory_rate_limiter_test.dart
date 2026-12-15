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

import 'package:fiber_scribe_backend/http.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

const _limit = RateLimit(key: 'memo', limit: 2, window: Duration(minutes: 1));

void main() {
  test('peeks without counting, and refuses a spent allowance', () async {
    final limiter = MemoryRateLimiter();
    for (var i = 0; i < 5; i++) {
      expect(await limiter.peek(_limit, 'bucket'), isA<Allowed>());
    }
    expect(limiter.counts, isEmpty);
    await limiter.hit(_limit, 'bucket');
    expect(
      await limiter.peek(_limit, 'bucket'),
      isA<Allowed>().having((d) => d.remaining, 'remaining', 1),
    );
    await limiter.hit(_limit, 'bucket');
    expect(await limiter.peek(_limit, 'bucket'), isA<Limited>());
    expect(await limiter.peek(_limit, 'other'), isA<Allowed>());
    expect(limiter.counts, {'memo:bucket': 2});
  });

  test('gives back one call, never past a refusal', () async {
    final limiter = MemoryRateLimiter();
    await limiter.hit(_limit, 'bucket');
    await limiter.refund(_limit, 'bucket');
    await limiter.refund(_limit, 'bucket');
    expect(limiter.counts, isEmpty);
    for (var i = 0; i < 3; i++) {
      await limiter.hit(_limit, 'bucket');
    }
    await limiter.refund(_limit, 'bucket');
    expect(await limiter.hit(_limit, 'bucket'), isA<Limited>());
  });
}
