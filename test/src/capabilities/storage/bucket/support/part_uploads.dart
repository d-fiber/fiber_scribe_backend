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
import 'package:fiber_scribe_backend/src/capabilities/storage/bucket/object_store.dart';
import 'package:test/test.dart';

/// [length] bytes that differ from one position to the next, so that a
/// part written twice or out of order shows.
Uint8List patterned(int length, {int seed = 0}) => Uint8List.fromList([
  for (var i = 0; i < length; i++) (i * 31 + seed) & 0xFF,
]);

/// The tests every store that writes in parts passes, against the store
/// [open] builds, under [name].
///
/// They write an object in two parts and in one, read it back whole, and
/// abandon an upload over an object that must stay as it was.
void partUploadTests(String name, CheckedObjectStore Function() open) {
  group('$name, in parts,', () {
    late CheckedObjectStore store;
    final keys = <String>[];

    setUp(() => store = open());
    tearDown(() async {
      await store.remove(keys, Visibility.private);
      keys.clear();
      await store.close();
    });

    String keyOf(String label) {
      final key = 'parts/$label/${Identifier.next()}';
      keys.add(key);
      return key;
    }

    test(
      'writes an object sent in two parts, readable once complete',
      () async {
        final key = keyOf('two');
        final first = patterned(uploadPartBytes);
        final last = patterned(1000, seed: 7);
        final upload = await store.openUpload(
          key,
          visibility: Visibility.private,
          contentType: 'video/mp4',
          inline: true,
        );
        await upload.send(first, sha256: sha256.convert(first).toString());

        expect(await store.get(key, Visibility.private), isNull);

        await upload.complete(last, sha256: sha256.convert(last).toString());

        expect(
          await store.getAtMost(key, Visibility.private, uploadPartBytes * 2),
          [...first, ...last],
        );
      },
    );

    test('writes an object completed by its only part', () async {
      final key = keyOf('one');
      final only = Uint8List.fromList(utf8.encode('a single short part'));
      final upload = await store.openUpload(
        key,
        visibility: Visibility.private,
        contentType: 'text/plain',
        inline: false,
      );
      await upload.complete(only, sha256: sha256.convert(only).toString());

      expect(await store.get(key, Visibility.private), only);
    });

    test('keeps what was at the key when an upload is abandoned', () async {
      final key = keyOf('abandoned');
      final before = Uint8List.fromList(utf8.encode('the object before'));
      await store.put(
        key,
        before,
        visibility: Visibility.private,
        contentType: 'text/plain',
        inline: false,
      );
      final first = patterned(uploadPartBytes);
      final upload = await store.openUpload(
        key,
        visibility: Visibility.private,
        contentType: 'video/mp4',
        inline: true,
      );
      await upload.send(first, sha256: sha256.convert(first).toString());
      await upload.abort();
      await upload.abort();

      expect(await store.get(key, Visibility.private), before);
    });
  });
}
