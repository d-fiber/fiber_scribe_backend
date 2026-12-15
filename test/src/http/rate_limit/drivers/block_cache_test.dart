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

import 'package:fiber_scribe_backend/src/http/rate_limit/drivers/block_cache.dart';
import 'package:test/test.dart';

void main() {
  test('refuses a bucket until its block ends', () async {
    final cache = BlockCache()..block('bucket', const Duration(milliseconds: 100));
    expect(cache.remaining('bucket'), isNotNull);
    expect(cache.remaining('other'), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(cache.remaining('bucket'), isNull);
  });

  test('forgets the oldest bucket once full', () {
    final cache = BlockCache();
    for (var index = 0; index <= BlockCache.capacity; index++) {
      cache.block('bucket $index', const Duration(minutes: 1));
    }
    expect(cache.remaining('bucket 0'), isNull);
    expect(cache.remaining('bucket 1'), isNotNull);
    expect(cache.remaining('bucket ${BlockCache.capacity}'), isNotNull);
  });
}
