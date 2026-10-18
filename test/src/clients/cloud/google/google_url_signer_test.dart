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

import 'package:test/test.dart';
import '../../../support/clients.dart';

const _email = 'test-iam-credentials@dummy-project-id.iam.gserviceaccount.com';

void main() {
  group('GoogleUrlSigner matches the V4 conformance cases of Cloud Storage:', () {
    final cases = [
      (
        'Simple GET',
        'test-bucket',
        'test-object',
        10,
        DateTime.utc(2019, 2, 1, 9),
        '00e2fb794ea93d7adb703edaebdd509821fcc7d4f1a79ac5c8d2b394df109320',
      ),
      (
        'Vary expiration and timestamp',
        'test-bucket',
        'test-object',
        20,
        DateTime.utc(2019, 3, 1, 9),
        '779f19fdb6fd381390e2d5af04947cf21750277ee3c20e0c97b7e46a1dff8907',
      ),
      (
        'Vary bucket and object',
        'test-bucket2',
        'test-object2',
        10,
        DateTime.utc(2019, 2, 1, 9),
        'a139afbf35ac30e9864f63197f79609731ab1b0ca166e2a456dba156fcd3f9ce',
      ),
      (
        'Forward Slashes should not be stripped',
        'test-bucket',
        '/path/with/slashes/under_score/amper&sand/file.ext',
        10,
        DateTime.utc(2019, 2, 1, 9),
        '63c601ecd6ccfec84f1113fc906609cbdf7651395f4300cecd96ddd2c35164f8',
      ),
    ];
    for (final (description, bucket, object, seconds, at, hash) in cases) {
      test(description, () {
        final request = GoogleUrlSigner.canonicalRequest(
          bucket: bucket,
          object: object,
          email: _email,
          at: at,
          expires: Duration(seconds: seconds),
        );
        final day = at.toIso8601String().substring(0, 10).replaceAll('-', '');
        expect(
          GoogleUrlSigner.stringToSign(request, at),
          'GOOG4-RSA-SHA256\n${day}T090000Z\n$day/auto/storage/goog4_request\n$hash',
        );
      });
    }
  });

  test('refuses an address valid under one second', () {
    expect(
      () => GoogleUrlSigner.canonicalRequest(
        bucket: 'b',
        object: 'o',
        email: _email,
        at: DateTime.utc(2026),
        expires: const Duration(milliseconds: 500),
      ),
      throwsArgumentError,
    );
  });

  test('refuses an address valid longer than Google accepts', () {
    expect(
      () => GoogleUrlSigner.canonicalRequest(
        bucket: 'b',
        object: 'o',
        email: _email,
        at: DateTime.utc(2026),
        expires: const Duration(days: 8),
      ),
      throwsArgumentError,
    );
  });
}
