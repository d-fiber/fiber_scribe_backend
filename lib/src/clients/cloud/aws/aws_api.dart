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

import 'package:engine/services.dart' show AwsSignedApi;
import 'package:scribe/src/clients/cloud/aws/aws_credential_chain.dart';
import 'package:scribe/src/clients/cloud/aws/aws_credentials.dart';
import 'package:scribe/src/clients/cloud/aws/aws_signer.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The HTTP API of one AWS service in one region, every call signed with
/// Signature Version 4 and the current credentials.
///
/// SQS and S3 both sign each call the same way: hash the body, sign the
/// headers with the credentials of the moment, send. This class holds the
/// signer, the credentials and the client, so a driver only builds its
/// requests. The signature, the hash of the body and the call run in Rust
/// (`scribe/core/services`), off the event loop and the same for every
/// language. S3 differs in two ways, which [AwsApi.s3] sets: it encodes the
/// path once, and it wants the hash of the body in a signed
/// `x-amz-content-sha256` header.
///
/// ```dart
/// final api = AwsApi(region: 'eu-west-3', service: 'sqs');
/// final response = await api.send(
///   'POST',
///   Uri.https('sqs.eu-west-3.amazonaws.com', '/'),
///   headers: {'x-amz-target': 'AmazonSQS.ListQueues'},
///   body: utf8.encode('{}'),
/// );
/// ```
final class AwsApi {
  /// The API of [service] in [region], signing with [credentials], the
  /// chain of the container by default.
  AwsApi({
    required String region,
    required String service,
    AwsCredentialChain? credentials,
    CloudClient? client,
  }) : this._(
         AwsSigner(region: region, service: service),
         credentials,
         client,
         s3: false,
       );

  /// The API of S3 in [region], whose paths are encoded once and whose
  /// calls carry the hash of their body in a signed header.
  AwsApi.s3({
    required String region,
    AwsCredentialChain? credentials,
    CloudClient? client,
  }) : this._(
         AwsSigner(region: region, service: 's3', encodePathTwice: false),
         credentials,
         client,
         s3: true,
       );

  /// An API signing as [_signer] describes, with [credentials] and
  /// [client], or new ones.
  AwsApi._(
    AwsSigner signer,
    AwsCredentialChain? credentials,
    CloudClient? client, {
    required bool s3,
  }) : this._over(
         signer,
         credentials ?? AwsCredentialChain(),
         client ?? CloudClient(),
         s3: s3,
       );

  /// An API signing as [_signer] describes, with [_credentials], through
  /// [_client].
  AwsApi._over(
    this._signer,
    this._credentials,
    this._client, {
    required bool s3,
  }) : _api = AwsSignedApi(
         _credentials.engine,
         _client.engine,
         region: _signer.region,
         service: _signer.service,
         s3: s3,
       );

  /// The Signature Version 4 signer of the service and region.
  final AwsSigner _signer;

  /// Where the keys that sign each call come from.
  final AwsCredentialChain _credentials;

  /// The client that sends every call.
  final CloudClient _client;

  /// The API in Rust, which signs and sends each call.
  final AwsSignedApi _api;

  /// The current credentials, for a driver that presigns a URL itself.
  Future<AwsCredentials> credentials() => _credentials.current();

  /// The signer, for a driver that presigns a URL itself.
  AwsSigner get signer => _signer;

  /// The response to [method] on [uri] with [headers] and [body], signed
  /// now, waited for at most [timeout] or the timeout of the client, and
  /// read up to [maxBytes] or the limit of the client.
  ///
  /// The signature covers the SHA-256 of [body], which this method computes
  /// unless the caller passes it as [payloadHash], in lower-case
  /// hexadecimal: a store that already hashed a large body for its own
  /// index saves a second pass over it. A [payloadHash] that is not the
  /// hash of [body] is refused by AWS, never stored. The `traceparent` of
  /// the request goes on the call after the signature, which does not name
  /// it.
  ///
  /// Throws a `CloudUnavailable` when the service cannot be reached, and a
  /// `CloudRefusal` when the answer is larger than allowed.
  ///
  /// ```dart
  /// await api.send('GET', uri, maxBytes: 5 * 1024 * 1024);
  /// await api.send('PUT', uri, body: bytes, payloadHash: checksum);
  /// ```
  Future<CloudResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    List<int>? body,
    Duration? timeout,
    int? maxBytes,
    String? payloadHash,
  }) => _call(
    method,
    uri,
    headers,
    body,
    timeout,
    maxBytes,
    payloadHash,
    poll: false,
  );

  /// The response to a call that AWS holds open on purpose, such as an SQS
  /// receive with `WaitTimeSeconds`, signed and read as [send] does, but
  /// sent on connections of its own.
  ///
  /// ```dart
  /// await api.poll('POST', endpoint, body: receive, timeout: const Duration(seconds: 30));
  /// ```
  Future<CloudResponse> poll(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    List<int>? body,
    Duration? timeout,
    int? maxBytes,
  }) => _call(method, uri, headers, body, timeout, maxBytes, null, poll: true);

  /// Releases the connections of the client and of the credentials chain.
  void close() {
    _client.close();
    _credentials.close();
  }

  /// Signs [method] on [uri] now and sends it, as [send] describes.
  Future<CloudResponse> _call(
    String method,
    Uri uri,
    Map<String, String> headers,
    List<int>? body,
    Duration? timeout,
    int? maxBytes,
    String? payloadHash, {
    required bool poll,
  }) async {
    final answer = await cloudCall(
      () => _api.send(
        method,
        uri,
        now: Clock.now(),
        headers: headers,
        body: body,
        timeout: timeout,
        maxBytes: maxBytes,
        payloadHash: payloadHash,
        unsigned: traceHeaders(headers),
        poll: poll,
      ),
    );
    return CloudResponse(answer.status, answer.headers, answer.body);
  }
}
