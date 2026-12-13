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

import 'package:engine/kit.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/process/config/kit_address.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The address of the buckets, read from `BUCKET_URL`, whose scheme picks
/// the driver.
///
/// ```text
/// s3://key:secret@files?endpoint=http://seaweedfs:8333   the VPS
/// s3://files?region=eu-west-3                             AWS, with the role of the container
/// gs://files                                              Google Cloud
/// ```
///
/// The name, `files` here, gives two buckets: `files-public` and
/// `files-private`. Credentials are written in the address only where no
/// role exists, on the VPS; a secret holding `/` or `+` is percent-encoded.
///
/// `BucketCapability.open` parses it, and `BucketCapability.storeFor` turns it into a store.
///
/// ```dart
/// final url = BucketUrl.parse('gs://files');
/// (url as GcsBucketUrl).publicBucket; // 'files-public'
/// ```
extension type BucketUrl._(BucketAddress _address) implements BucketAddress {
  /// The address in [raw].
  ///
  /// Throws a [ConfigurationError] naming `BUCKET_URL` when it is not
  /// usable. The message never quotes the address, which may hold a secret.
  ///
  /// The kit reads it, so that a server in any language accepts and
  /// refuses the same addresses.
  factory BucketUrl.parse(String raw) =>
      BucketUrl._(configuredAddress(() => readBucketAddress(raw)));

  /// The bucket of the objects of [visibility].
  ///
  /// ```dart
  /// BucketUrl.parse('s3://files').bucketOf(Visibility.private); // files-private
  /// ```
  String bucketOf(Visibility visibility) => switch (visibility) {
    Visibility.public => publicBucket,
    Visibility.private => privateBucket,
  };
}

/// Buckets that speak the S3 API: SeaweedFS on the VPS, S3 on AWS.
///
/// [S3Address.endpoint] is the server for anything but S3 itself, which
/// is then addressed with the bucket in the path; null for S3, addressed
/// with the bucket in the host.
extension type S3BucketUrl._(S3Address _address)
    implements S3Address, BucketUrl {}

/// Buckets on Google Cloud Storage, on an emulator reached in plain HTTP
/// without a token when [GcsAddress.emulator] is set.
extension type GcsBucketUrl._(GcsAddress _address)
    implements GcsAddress, BucketUrl {}
