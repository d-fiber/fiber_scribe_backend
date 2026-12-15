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
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../support/environment.dart';
import '../support/part_uploads.dart';

void main() {
  setUpAll(createS3Buckets);

  objectStoreConformity(
    'S3ObjectStore on SeaweedFS',
    () => S3ObjectStore(BucketUrl.parse(s3TestUrl()) as S3BucketUrl),
    overHttp: true,
    enforcesAccess: true,
  );

  partUploadTests(
    'S3ObjectStore on SeaweedFS',
    () => S3ObjectStore(BucketUrl.parse(s3TestUrl()) as S3BucketUrl),
  );

  test('refuses a request signed with the wrong secret', () async {
    final wrong = s3TestUrl().replaceFirst('backend-secret', 'not-the-secret');
    final store = S3ObjectStore(BucketUrl.parse(wrong) as S3BucketUrl);
    addTearDown(store.close);
    expect(
      () => store.get('any', Visibility.private),
      throwsA(isA<CloudRefusal>()),
    );
  });

  test('reads an object only up to the size its caller declared', () async {
    final store = S3ObjectStore(BucketUrl.parse(s3TestUrl()) as S3BucketUrl);
    final key = 'bounded/${Identifier.next()}';
    addTearDown(() async {
      await store.remove([key], Visibility.private);
      await store.close();
    });
    await store.put(
      key,
      Uint8List(2048),
      visibility: Visibility.private,
      contentType: 'application/octet-stream',
      inline: false,
    );

    expect(
      await store.getAtMost(key, Visibility.private, 2048),
      hasLength(2048),
    );
    await expectLater(
      store.getAtMost(key, Visibility.private, 1024),
      throwsA(isA<CloudRefusal>()),
    );
  });

  test('writes with the hash its caller computed', () async {
    final store = S3ObjectStore(BucketUrl.parse(s3TestUrl()) as S3BucketUrl);
    final key = 'hashed/${Identifier.next()}';
    addTearDown(() async {
      await store.remove([key], Visibility.private);
      await store.close();
    });
    final bytes = Uint8List.fromList(utf8.encode('hashed once'));

    await store.putHashed(
      key,
      bytes,
      sha256: sha256.convert(bytes).toString(),
      visibility: Visibility.private,
      contentType: 'text/plain',
      inline: false,
    );

    expect(await store.get(key, Visibility.private), bytes);
  });
}
