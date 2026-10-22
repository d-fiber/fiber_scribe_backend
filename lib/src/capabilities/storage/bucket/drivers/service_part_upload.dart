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

import 'package:engine/services.dart' show PartUploadHandle;
import 'package:scribe/src/capabilities/storage/bucket/object_store.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/types/values/clock.dart';

/// A [PartUpload] whose parts go through an upload of the object store of
/// `scribe/core/services`, to S3 or to Cloud Storage, each call carrying the
/// time of the clock of scribe.
///
/// ```dart
/// final upload = ServicePartUpload(await store.openUpload('k', now: Clock.now(), private: true, contentType: 'text/plain', inline: true));
/// await upload.complete(bytes, sha256: checksum);
/// ```
final class ServicePartUpload implements PartUpload {
  /// The upload of [_upload].
  ServicePartUpload(this._upload);

  /// The upload in Rust.
  final PartUploadHandle _upload;

  @override
  Future<void> send(Uint8List part, {required String sha256}) => cloudCall(
    () => _upload.send(part, sha256: sha256, now: Clock.now()),
  );

  @override
  Future<void> complete(Uint8List part, {required String sha256}) => cloudCall(
    () => _upload.complete(part, sha256: sha256, now: Clock.now()),
  );

  @override
  Future<void> abort() => cloudCall(() => _upload.abort(now: Clock.now()));
}
