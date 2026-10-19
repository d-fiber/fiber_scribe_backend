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
import 'package:scribe/src/clients/cloud/aws/aws_credentials.dart';

/// Signs a request for one AWS service in one region, with Signature
/// Version 4.
///
/// AWS refuses any call that does not carry this signature, and the SDKs
/// that compute it are not available in Dart, so the brokers and the stores
/// that talk to SQS or S3 sign their requests with this class. The
/// signature is computed by the kit of the engine (`AwsRequestSigner`), so
/// a TypeScript project signs each call the same way.
///
/// [sign] gives the headers of a call sent now, [presign] an address that
/// anyone can use until it expires. Every header passed to [sign] is signed,
/// so a header added after signing makes AWS refuse the call.
///
/// A caller builds one signer per service and region, and signs each request
/// with the credentials of the moment.
///
/// ```dart
/// const signer = AwsSigner(region: 'eu-west-3', service: 'sqs');
/// final headers = signer.sign(
///   method: 'POST',
///   uri: uri,
///   headers: {'content-type': 'application/x-amz-json-1.0'},
///   payloadHash: AwsSigner.hash(body),
///   credentials: credentials,
///   at: Clock.now(),
/// );
/// ```
final class AwsSigner {
  /// A signer for [service] in [region].
  ///
  /// [encodePathTwice] follows the rule of every service but S3, which
  /// encodes each path segment once.
  const AwsSigner({
    required this.region,
    required this.service,
    this.encodePathTwice = true,
  });

  /// The region the request is sent to, such as `eu-west-3`.
  final String region;

  /// The signing name of the service, such as `sqs` or `s3`.
  final String service;

  /// Whether each path segment is encoded twice in the canonical request.
  final bool encodePathTwice;

  /// The hexadecimal SHA-256 of [bytes], as the payload hash expects it.
  ///
  /// It hashes in place; a body of a mebibyte or more goes through
  /// `sha256Hex` of `payload_hash.dart`, which hashes it on another
  /// isolate.
  static String hash(List<int> bytes) => sha256Hex(bytes);

  /// The hash of an empty payload.
  static final String emptyHash = hash(const []);

  /// The signer of the kit for the service and region of this one.
  AwsRequestSigner get _kit => AwsRequestSigner(
    region: region,
    service: service,
    encodePathTwice: encodePathTwice,
  );

  /// The headers that sign a request of [method] to [uri].
  ///
  /// The answer holds [headers], `x-amz-date`, `x-amz-security-token` for
  /// temporary [credentials], and `authorization`, sorted by name with
  /// `authorization` last. The `host` header is signed as the HTTP client
  /// sends it, the host followed by the port when the port is not the
  /// default one, and is not part of the answer.
  Map<String, String> sign({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    required String payloadHash,
    required AwsCredentials credentials,
    required DateTime at,
  }) => _kit.sign(
    method: method,
    uri: uri,
    headers: headers,
    payloadHash: payloadHash,
    keys: _keys(credentials),
    at: at,
  );

  /// [uri] with the query that lets anyone holding it send [method] to it
  /// until [expires] has passed, without credentials of their own.
  ///
  /// Only `host` is signed, and the payload is not, so the address works
  /// from a browser. AWS accepts at most seven days.
  ///
  /// Throws an [ArgumentError] when [expires] is not from one second to
  /// seven days.
  Uri presign({
    required String method,
    required Uri uri,
    required AwsCredentials credentials,
    required DateTime at,
    required Duration expires,
  }) => _kit.presign(
    method: method,
    uri: uri,
    keys: _keys(credentials),
    at: at,
    expires: expires,
  );

  /// [credentials] as the kit takes them.
  static AwsKeys _keys(AwsCredentials credentials) => AwsKeys(
    credentials.accessKeyId,
    credentials.secretAccessKey,
    credentials.sessionToken,
  );
}
