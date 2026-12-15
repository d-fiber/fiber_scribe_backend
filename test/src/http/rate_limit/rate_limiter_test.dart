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

import 'dart:io';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/http/rate_limit/drivers/valkey_rate_limiter.dart';
import 'package:test/test.dart';
import '../../support/clients.dart';

void main() {
  tearDown(() {
    RateLimiter.port = null;
    RateLimiter.peekPort = null;
    RateLimiter.refundPort = null;
  });

  test('refuses to hand out the limiter before it is opened', () {
    expect(() => RateLimiter.current, throwsA(isA<BindingError>()));
  });

  test('counts in memory before it is opened', () async {
    const limit = RateLimit(
      key: 'test:local',
      limit: 2,
      window: Duration(minutes: 1),
    );
    final bucket = Identifier.next();

    expect(await RateLimiter.port(limit, bucket), isA<Allowed>());
    expect(await RateLimiter.port(limit, bucket), isA<Allowed>());
    expect(await RateLimiter.peekPort(limit, bucket), isA<Limited>());
    expect(await RateLimiter.port(limit, bucket), isA<Limited>());
  });

  test('counts each limit apart for one bucket before it is opened', () async {
    const first = RateLimit(
      key: 'test:local-first',
      limit: 1,
      window: Duration(minutes: 1),
    );
    const second = RateLimit(
      key: 'test:local-second',
      limit: 1,
      window: Duration(minutes: 1),
    );
    final bucket = Identifier.next();

    expect(await RateLimiter.port(first, bucket), isA<Allowed>());
    expect(
      await RateLimiter.port(second, bucket),
      isA<Allowed>(),
      reason: 'a call under one limit must not spend the quota of another',
    );
    expect(await RateLimiter.peekPort(second, bucket), isA<Limited>());
  });

  test('gives back what its counting port counted', () async {
    const limit = RateLimit(
      key: 'test:refund',
      limit: 1,
      window: Duration(minutes: 1),
    );
    final limiter = RateLimiter.useMemory();

    expect(await RateLimiter.port(limit, 'a'), isA<Allowed>());
    await RateLimiter.refundPort(limit, 'a');
    expect(limiter.counts, isEmpty);
    expect(await RateLimiter.port(limit, 'a'), isA<Allowed>());
  });

  test('answers the port a test set, and forgets it on null', () async {
    const limit = RateLimit(
      key: 'test:memory',
      limit: 1,
      window: Duration(minutes: 1),
    );
    final limiter = RateLimiter.useMemory();

    expect(await RateLimiter.port(limit, 'a'), isA<Allowed>());
    expect(await RateLimiter.port(limit, 'a'), isA<Limited>());
    expect(limiter.counts, {'test:memory:a': 2});
    RateLimiter.port = null;
    expect(await RateLimiter.port(limit, 'b'), isA<Allowed>());
  });

  test('fills its ports with the Valkey limiter when opened', () async {
    await Valkey.open(Platform.environment['VALKEY_TEST_URL'] ?? '');
    addTearDown(Valkey.close);
    RateLimiter.open();
    const limit = RateLimit(
      key: 'test:port',
      limit: 1000,
      window: Duration(seconds: 1),
    );
    expect(await RateLimiter.port(limit, Identifier.next()), isA<Allowed>());
    expect(
      await RateLimiter.peekPort(limit, Identifier.next()),
      isA<Allowed>(),
    );
    expect(RateLimiter.current, isA<ValkeyRateLimiter>());
  });
}
