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
import 'package:fiber_scribe_backend/src/http/rate_limit/drivers/local_rate_limiter.dart';
import 'package:test/test.dart';

RateLimit _limit({
  int limit = 3,
  Duration window = const Duration(seconds: 10),
  Duration penalty = const Duration(milliseconds: 100),
  Duration maxPenalty = const Duration(seconds: 10),
}) => RateLimit(
  key: 'local',
  limit: limit,
  window: window,
  penalty: penalty,
  maxPenalty: maxPenalty,
);

Duration _retryAfter(RateDecision decision) => switch (decision) {
  Limited(:final retryAfter) => retryAfter,
  Allowed() => fail('expected a refusal, got an allowance'),
};

void main() {
  late LocalRateLimiter limiter;

  setUp(() => limiter = LocalRateLimiter());

  test('allows a burst up to the limit, counting the calls left', () {
    final limit = _limit();
    final remaining = [
      for (var call = 0; call < 3; call++)
        switch (limiter.hit(limit, 'bucket')) {
          Allowed(:final remaining) => remaining,
          Limited() => -1,
        },
    ];
    expect(remaining, [2, 1, 0]);
    expect(limiter.hit(limit, 'bucket'), isA<Limited>());
  });

  test('blocks for the penalty, doubled at each repeat offence', () async {
    final limit = _limit(limit: 1);
    limiter.hit(limit, 'bucket');
    final first = _retryAfter(limiter.hit(limit, 'bucket'));
    expect(first, lessThanOrEqualTo(limit.penalty));
    await Future<void>.delayed(first + const Duration(milliseconds: 10));
    limiter.hit(limit, 'bucket');
    final second = _retryAfter(limiter.hit(limit, 'bucket'));
    expect(second, greaterThan(const Duration(milliseconds: 150)));
    expect(second, lessThanOrEqualTo(const Duration(milliseconds: 200)));
  });

  test('never blocks longer than the maximum penalty', () {
    final limit = _limit(
      limit: 1,
      penalty: const Duration(seconds: 1),
      maxPenalty: const Duration(milliseconds: 1500),
    );
    limiter.hit(limit, 'bucket');
    expect(
      _retryAfter(limiter.hit(limit, 'bucket')),
      lessThanOrEqualTo(limit.maxPenalty),
    );
  });

  test('does not count calls made while blocked', () async {
    final limit = _limit(limit: 1, penalty: const Duration(seconds: 1));
    limiter.hit(limit, 'bucket');
    final first = _retryAfter(limiter.hit(limit, 'bucket'));
    for (var call = 0; call < 5; call++) {
      limiter.hit(limit, 'bucket');
    }
    expect(_retryAfter(limiter.hit(limit, 'bucket')), lessThan(first));
  });

  test('gives the allowance back over the window', () async {
    final limit = _limit(limit: 2, window: const Duration(milliseconds: 200));
    limiter
      ..hit(limit, 'bucket')
      ..hit(limit, 'bucket');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(limiter.hit(limit, 'bucket'), isA<Allowed>());
  });

  test('peeks without counting, and refuses a spent allowance', () {
    final limit = _limit(limit: 2);
    for (var call = 0; call < 5; call++) {
      expect(limiter.peek(limit, 'bucket'), isA<Allowed>());
    }
    limiter
      ..hit(limit, 'bucket')
      ..hit(limit, 'bucket');
    expect(limiter.peek(limit, 'bucket'), isA<Limited>());
  });

  test('gives back one call, never lifting a block', () {
    final limit = _limit(limit: 2);
    limiter
      ..hit(limit, 'bucket')
      ..hit(limit, 'bucket')
      ..refund(limit, 'bucket');
    expect(limiter.hit(limit, 'bucket'), isA<Allowed>());
    expect(limiter.hit(limit, 'bucket'), isA<Limited>());
    limiter.refund(limit, 'bucket');
    expect(limiter.hit(limit, 'bucket'), isA<Limited>());
  });

  test('forgets the least recently used bucket once full', () {
    final limit = _limit(limit: 1);
    limiter.hit(limit, 'first');
    for (var index = 0; index < LocalRateLimiter.capacity; index++) {
      limiter.hit(limit, 'bucket $index');
    }
    expect(limiter.hit(limit, 'first'), isA<Allowed>());
    expect(
      limiter.hit(limit, 'bucket ${LocalRateLimiter.capacity - 1}'),
      isA<Limited>(),
    );
  });

  test('forgets every bucket once cleared', () {
    final limit = _limit(limit: 1);
    limiter
      ..hit(limit, 'bucket')
      ..clear();
    expect(limiter.hit(limit, 'bucket'), isA<Allowed>());
  });
}
