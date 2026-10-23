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

import 'package:scribe/src/capabilities/storage/bucket/object_store.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/types/values/identifier.dart';
import 'package:test/test.dart';

/// Registers the tests every [ObjectStore] must pass, against the store
/// [create] builds.
///
/// [overHttp] fetches public and signed addresses with an HTTP client, as a
/// browser would; [enforcesAccess] also checks that a private object is not
/// served at a public address and that a signed address stops working once
/// expired, which an emulator may not enforce.
///
/// A store that implements [ResumableObjectStore] also closes an upload
/// with its last part, sent twice, reads it back by ranges, and abandons
/// an upload, twice; another store skips those two tests. [takesPartsAgain]
/// also sends a part before the last twice, which the emulator of Cloud
/// Storage gets wrong: it appends the part again instead of reading its
/// range, where Cloud Storage itself drops the bytes it holds.
///
/// ```dart
/// objectStoreConformity('S3ObjectStore', () => S3ObjectStore(url), overHttp: true);
/// ```
void objectStoreConformity(
  String description,
  ObjectStore Function() create, {
  bool overHttp = false,
  bool enforcesAccess = false,
  bool takesPartsAgain = true,
}) {
  group('$description keeps the promises of ObjectStore:', () {
    late ObjectStore store;
    late String key;
    final bytes = Uint8List.fromList(List.generate(4096, (i) => i % 251));

    setUp(() {
      store = create();
      key = 'conformity/${Identifier.next()}/file';
    });
    tearDown(() async {
      await store.remove([key], Visibility.public);
      await store.remove([key], Visibility.private);
      await store.close();
    });

    Future<void> put(Visibility visibility, [Uint8List? content]) => store.put(
      key,
      content ?? bytes,
      visibility: visibility,
      contentType: 'application/pdf',
      inline: true,
    );

    test('reads back byte for byte what it wrote', () async {
      await put(Visibility.private);
      expect(await store.get(key, Visibility.private), bytes);
    });

    test('answers null for a key never written', () async {
      expect(await store.get(key, Visibility.public), isNull);
    });

    test('keeps the two buckets apart', () async {
      await put(Visibility.private);
      expect(await store.get(key, Visibility.public), isNull);
    });

    test('replaces an object written again at the same key', () async {
      await put(Visibility.public);
      await put(Visibility.public, Uint8List.fromList([1, 2, 3]));
      expect(await store.get(key, Visibility.public), [1, 2, 3]);
    });

    test('closes a resumable upload with its last part, sent again or '
        'not, and reads it back by ranges', () async {
      final resumable = store;
      if (resumable is! ResumableObjectStore) {
        markTestSkipped('$description keeps no resumable upload.');
        return;
      }
      const part = uploadPartBytes;
      final file = Uint8List.fromList(
        List.generate(part + 1000, (i) => i * 7 % 251),
      );
      final handle = await resumable.openResumable(key);
      for (var round = 0; round < (takesPartsAgain ? 2 : 1); round++) {
        await resumable.sendResumable(
          key,
          handle,
          file.sublist(0, part),
          number: 1,
          offset: 0,
          total: file.length,
        );
      }
      for (var round = 0; round < 2; round++) {
        await resumable.sendResumable(
          key,
          handle,
          file.sublist(part),
          number: 2,
          offset: part,
          total: file.length,
        );
      }

      expect(await store.get(key, Visibility.private), file);
      expect(
        await resumable.getRange(key, Visibility.private, part - 10, part + 10),
        file.sublist(part - 10, part + 10),
      );
      expect(
        await resumable.getRange(key, Visibility.private, part, part + 5000),
        file.sublist(part),
      );
      expect(
        await resumable.getRange('$key-absent', Visibility.private, 0, 10),
        isNull,
      );
    });

    test('abandons a resumable upload, and one it no longer knows', () async {
      final resumable = store;
      if (resumable is! ResumableObjectStore) {
        markTestSkipped('$description keeps no resumable upload.');
        return;
      }
      final handle = await resumable.openResumable(key);
      await resumable.sendResumable(
        key,
        handle,
        Uint8List.fromList(List.filled(uploadPartBytes, 1)),
        number: 1,
        offset: 0,
        total: uploadPartBytes + 1,
      );
      await resumable.abortResumable(key, handle);
      await resumable.abortResumable(key, handle);

      expect(await store.get(key, Visibility.private), isNull);
    });

    test('removes an object, and a key without one without failing', () async {
      await put(Visibility.public);
      await store.remove([key, '$key-absent'], Visibility.public);
      expect(await store.get(key, Visibility.public), isNull);
    });

    if (overHttp) {
      test('serves a public object without a token, with its type', () async {
        await put(Visibility.public);
        final (status, type, body) = await _fetch(store.publicUrl(key));
        expect(status, 200);
        expect(type, startsWith('application/pdf'));
        expect(body, bytes);
      });

      test('serves a private object at its signed address', () async {
        await put(Visibility.private);
        final (status, _, body) = await _fetch(
          await store.signedUrl(key, const Duration(minutes: 5)),
        );
        expect(status, 200);
        expect(body, bytes);
      });
    }

    if (overHttp && enforcesAccess) {
      test('does not serve a private object at a public address', () async {
        await put(Visibility.private);
        final publicAddress = store.publicUrl(key);
        final privateAddress = publicAddress.replace(
          path: publicAddress.path.replaceFirst('-public/', '-private/'),
        );
        final (status, _, _) = await _fetch(privateAddress);
        expect(status, isNot(200));
      });

      test('stops serving a signed address once it has expired', () async {
        await put(Visibility.private);
        final address = await store.signedUrl(key, const Duration(seconds: 1));
        await Future<void>.delayed(const Duration(milliseconds: 2500));
        final (status, _, _) = await _fetch(address);
        expect(status, isNot(200));
      });
    }
  });
}

/// The status, the media type and the body of a plain GET of [address],
/// as a browser would send it.
Future<(int, String?, List<int>)> _fetch(Uri address) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(address)).close();
    final body = <int>[];
    await response.forEach(body.addAll);
    return (response.statusCode, response.headers.contentType?.mimeType, body);
  } finally {
    client.close(force: true);
  }
}
