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

import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/process/config/service_address.dart';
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
sealed class BucketUrl {
  /// The address of the buckets named [name].
  const BucketUrl(this.name);

  /// The address in [raw].
  ///
  /// Throws a [ConfigurationError] naming `BUCKET_URL` when it is not
  /// usable. The message never quotes the address, which may hold a secret.
  factory BucketUrl.parse(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || !_name.hasMatch(uri.host)) {
      throw ConfigurationError.invalid(
        _variable,
        'an s3:// or gs:// address whose name is 3 to 55 lowercase letters, '
        'digits or dashes',
      );
    }
    return switch (uri.scheme) {
      's3' => S3BucketUrl._fromUri(uri),
      'gs' => GcsBucketUrl._fromUri(uri),
      _ => throw ConfigurationError.unsupportedScheme(
        _variable,
        's3:// or gs://',
      ),
    };
  }

  /// The variable the address is read from, which refusals name.
  static const String _variable = 'BUCKET_URL';

  /// The form of a name, 3 to 55 lowercase letters, digits or dashes, not
  /// starting or ending with a dash.
  static final RegExp _name = RegExp(r'^[a-z0-9][a-z0-9-]{1,53}[a-z0-9]$');

  /// The name both buckets start with.
  final String name;

  /// The bucket of public objects.
  String get publicBucket => '$name-public';

  /// The bucket of private objects.
  String get privateBucket => '$name-private';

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
final class S3BucketUrl extends BucketUrl {
  /// The S3 buckets named [name], signed for [region].
  const S3BucketUrl._(
    super.name, {
    required this.region,
    required this.endpoint,
    this.accessKey,
    this.secretKey,
  });

  /// The S3 address [uri] holds.
  ///
  /// The region is `us-east-1` unless given, and S3 itself, without an
  /// endpoint, needs it given. Throws a [ConfigurationError] for an endpoint
  /// that is not http or https, a missing region, or credentials without a
  /// secret.
  factory S3BucketUrl._fromUri(Uri uri) {
    final query = uri.queryParameters;
    final region = query['region'] ?? 'us-east-1';
    final endpoint = query['endpoint'];
    final parsed = endpoint == null ? null : Uri.tryParse(endpoint);
    if (endpoint != null &&
        (parsed == null ||
            !(parsed.isScheme('http') || parsed.isScheme('https')))) {
      throw ConfigurationError.invalid(
        BucketUrl._variable,
        'an http(s) endpoint',
      );
    }
    if (endpoint == null && query['region'] == null) {
      throw ConfigurationError.invalid(
        BucketUrl._variable,
        'a region for S3, or an endpoint for another server',
      );
    }
    final (:user, :password) = ServiceAddress(uri).credentials;
    if ((user == null) != (password == null)) {
      throw ConfigurationError.invalid(
        BucketUrl._variable,
        'key:secret@ before the name',
      );
    }
    return S3BucketUrl._(
      uri.host,
      region: region,
      endpoint: parsed,
      accessKey: user,
      secretKey: password,
    );
  }

  /// The region the requests are signed for.
  final String region;

  /// The server, for anything but S3 itself, which is then addressed with
  /// the bucket in the path; null for S3, addressed with the bucket in the
  /// host.
  final Uri? endpoint;

  /// The access key, or null to use the role of the container.
  final String? accessKey;

  /// The secret key, or null to use the role of the container.
  final String? secretKey;
}

/// Buckets on Google Cloud Storage.
final class GcsBucketUrl extends BucketUrl {
  /// The Cloud Storage buckets named [name], on [emulator] when given.
  const GcsBucketUrl._(super.name, {this.emulator});

  /// The Cloud Storage address [uri] holds.
  factory GcsBucketUrl._fromUri(Uri uri) =>
      GcsBucketUrl._(uri.host, emulator: uri.queryParameters['emulator']);

  /// The `host:port` of an emulator, reached in plain HTTP without a token,
  /// or null for Cloud Storage itself.
  final String? emulator;
}
