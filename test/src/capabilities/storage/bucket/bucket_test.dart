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
import 'dart:typed_data';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/storage/bucket/object_store.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import 'support/environment.dart';
import 'support/images.dart';
import 'support/part_uploads.dart';

final Uint8List _png = plainPng;

Future<(int, List<int>)> _fetch(Uri address) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(address)).close();
    final body = <int>[];
    await response.forEach(body.addAll);
    return (response.statusCode, body);
  } finally {
    client.close(force: true);
  }
}

void main() {
  setUpAll(createS3Buckets);

  setUp(() async {
    await TestDatabase.open();
    await BucketCapability.open(s3TestUrl());
    await Postgres.migrate();
  });
  tearDown(() async {
    await BucketCapability.reset();
    await TestDatabase.close();
    Migrations.reset();
  });

  test(
    'serves an upload through S3 at its public address, and forgets it once removed',
    () async {
      final avatar = BucketClientBuilder('avatar')
        ..public('people/{id}/avatar')
        ..accept(const [FileType.png], maxSize: const Size.kilobytes(1));
      final id = Identifier.next();
      final result = await avatar.upload(_png, [id], filename: 'a.png');
      final address = (result as Stored).object.url!;
      final (status, body) = await _fetch(address);
      expect(status, 200);
      expect(body, _png);
      await avatar.remove([id]);
      final (after, _) = await _fetch(address);
      expect(after, isNot(200));
    },
  );

  test('streams a file larger than a part through S3, and reads it back '
      'whole', () async {
    final videos = BucketClientBuilder('videos')
      ..private('videos/{id}')
      ..accept(const [FileType.mp4], maxSize: const Size.megabytes(20));
    final video = patterned(2 * uploadPartBytes + 4321)..setAll(4, 'ftypisom'.codeUnits);
    final id = Identifier.next();
    addTearDown(() => videos.remove([id]));

    final result = await videos.uploadStream(
      Stream.fromIterable([
        for (var start = 0; start < video.length; start += 1 << 20)
          Uint8List.sublistView(
            video,
            start,
            start + (1 << 20) > video.length ? video.length : start + (1 << 20),
          ),
      ]),
      [id],
      filename: 'holiday.mp4',
      length: video.length,
    );

    expect((result as Stored).object.byteSize, video.length);
    expect(await videos.read([id]), video);
  });
}
