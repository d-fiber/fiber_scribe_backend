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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

void main() {
  test(
    'reads an S3 address with its keys and endpoint, and names two buckets',
    () {
      final url =
          BucketUrl.parse(
                's3://key:se%2Fcret@files?endpoint=http://seaweedfs:8333',
              )
              as S3BucketUrl;
      expect(
        (url.accessKey, url.secretKey, url.endpoint?.host),
        ('key', 'se/cret', 'seaweedfs'),
      );
      expect(
        (url.publicBucket, url.privateBucket),
        ('files-public', 'files-private'),
      );
    },
  );

  test(
    'reads an S3 address with only a region, for the role of the container',
    () {
      final url = BucketUrl.parse('s3://files?region=eu-west-3') as S3BucketUrl;
      expect(
        (url.region, url.endpoint, url.accessKey),
        ('eu-west-3', null, null),
      );
    },
  );

  test('reads a Cloud Storage address', () {
    expect(BucketUrl.parse('gs://files'), isA<GcsBucketUrl>());
  });

  test('refuses what it cannot use, without quoting the address', () {
    for (final raw in [
      's3://files',
      'ftp://files',
      's3://fi_les?region=x',
      's3://f?region=x',
      's3://key@files?region=x',
      's3://files?endpoint=ftp://x',
      's3://${'a' * 56}?region=x',
    ]) {
      expect(
        () => BucketUrl.parse(raw),
        throwsA(
          isA<ConfigurationError>().having(
            (e) => e.message,
            'message',
            isNot(contains(raw)),
          ),
        ),
        reason: raw,
      );
    }
  });
}
