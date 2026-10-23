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

import 'dart:typed_data';

import 'package:engine/services.dart' show ObjectStoreHandle;
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/storage/bucket/object_store.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/signing/payload_hash.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The resumable uploads and the ranges of a store of
/// `scribe/core/services`, which the drivers of S3 and Cloud Storage share,
/// since both reach the same handle of Rust.
///
/// The SHA-256 of each part is computed only for a store that signs it
/// ([signsParts]), S3; Cloud Storage authenticates the call by its token
/// and would throw away a hash of 8 MiB, about 4 ms of work.
///
/// ```dart
/// final class S3ObjectStore with ServiceResumable implements CheckedObjectStore { ... }
/// ```
mixin ServiceResumable implements ResumableObjectStore {
  /// The store in Rust that every call goes through.
  @protected
  ObjectStoreHandle get serviceStore;

  /// Whether the store signs the SHA-256 of each part it receives.
  @protected
  bool get signsParts;

  @override
  Future<String> openResumable(String key) => cloudCall(
    () => serviceStore.openResumable(
      key,
      now: Clock.now(),
      private: true,
      contentType: 'application/octet-stream',
      inline: false,
    ),
  );

  @override
  Future<void> sendResumable(
    String key,
    String handle,
    Uint8List part, {
    required int number,
    required int offset,
    required int total,
  }) async {
    final sha256 = signsParts ? await sha256Hex(part) : '';
    await cloudCall(
      () => serviceStore.sendResumable(
        key,
        handle,
        part,
        now: Clock.now(),
        private: true,
        number: number,
        offset: offset,
        total: total,
        sha256: sha256,
      ),
    );
  }

  @override
  Future<void> abortResumable(String key, String handle) => cloudCall(
    () => serviceStore.abortResumable(
      key,
      handle,
      now: Clock.now(),
      private: true,
    ),
  );

  @override
  Future<Uint8List?> getRange(
    String key,
    Visibility visibility,
    int start,
    int end,
  ) => cloudCall(
    () => serviceStore.getRange(
      key,
      now: Clock.now(),
      private: visibility == Visibility.private,
      start: start,
      end: end,
    ),
  );
}
