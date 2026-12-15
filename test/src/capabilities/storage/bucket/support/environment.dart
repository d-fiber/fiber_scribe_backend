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
import 'dart:io';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import '../../../../support/clients.dart';

/// The value of the test variable [name], or a failure that says how to
/// start what it points at.
String testUrl(String name, String example) {
  final url = Platform.environment[name];
  if (url == null || url.isEmpty) {
    throw StateError(
      '$name is not set. Start the services that ci.yml starts\n'
      'and set $name to $example',
    );
  }
  return url;
}

/// The SeaweedFS of the dev stack, through its S3 API.
String s3TestUrl() => testUrl(
  'S3_TEST_URL',
  's3://backend:backend-secret@fiber-test?endpoint=http://127.0.0.1:59402',
);

/// The Cloud Storage emulator of the dev stack.
String gcsTestUrl() => testUrl('GCS_TEST_URL', 'gs://fiber-test?emulator=127.0.0.1:59403');

/// Creates the two buckets of [address], [s3TestUrl] by default, when they
/// do not exist yet.
Future<void> createS3Buckets([String? address]) async {
  final url = BucketUrl.parse(address ?? s3TestUrl()) as S3BucketUrl;
  for (final bucket in [url.publicBucket, url.privateBucket]) {
    final response = await _sendToS3(url, 'PUT', bucket);
    if (response.status != 409) response.ensureSuccess('create $bucket');
  }
}

/// Removes the two buckets of [address], once empty.
Future<void> dropS3Buckets(String address) async {
  final url = BucketUrl.parse(address) as S3BucketUrl;
  for (final bucket in [url.publicBucket, url.privateBucket]) {
    final response = await _sendToS3(url, 'DELETE', bucket);
    if (response.status != 404) response.ensureSuccess('drop $bucket');
  }
}

/// Creates the two buckets of [address] in the Cloud Storage emulator,
/// when they do not exist yet.
Future<void> createGcsBuckets(String address) async {
  final url = BucketUrl.parse(address) as GcsBucketUrl;
  final client = CloudClient();
  try {
    for (final bucket in [url.publicBucket, url.privateBucket]) {
      final response = await client.send(
        'POST',
        Uri.parse('http://${url.emulator}/storage/v1/b?project=test'),
        headers: {'content-type': 'application/json'},
        body: utf8.encode(jsonEncode({'name': bucket})),
      );
      if (response.status != 409) response.ensureSuccess('create $bucket');
    }
  } finally {
    client.close();
  }
}

/// Removes the two buckets of [address] from the Cloud Storage emulator,
/// once empty.
Future<void> dropGcsBuckets(String address) async {
  final url = BucketUrl.parse(address) as GcsBucketUrl;
  final client = CloudClient();
  try {
    for (final bucket in [url.publicBucket, url.privateBucket]) {
      final response = await client.send(
        'DELETE',
        Uri.parse('http://${url.emulator}/storage/v1/b/$bucket'),
      );
      if (response.status != 404) response.ensureSuccess('drop $bucket');
    }
  } finally {
    client.close();
  }
}

/// The answer of SeaweedFS to [method] on [bucket], signed with the keys of
/// [url].
Future<CloudResponse> _sendToS3(
  S3BucketUrl url,
  String method,
  String bucket,
) async {
  final signer = AwsSigner(
    region: url.region,
    service: 's3',
    encodePathTwice: false,
  );
  final client = CloudClient();
  try {
    final uri = url.endpoint!.replace(path: '/$bucket');
    final headers = signer.sign(
      method: method,
      uri: uri,
      headers: {'x-amz-content-sha256': AwsSigner.emptyHash},
      payloadHash: AwsSigner.emptyHash,
      credentials: AwsCredentials(
        accessKeyId: url.accessKey!,
        secretAccessKey: url.secretKey!,
      ),
      at: Clock.now(),
    );
    return await client.send(method, uri, headers: headers);
  } finally {
    client.close();
  }
}
