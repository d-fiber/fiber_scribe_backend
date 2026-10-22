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

import 'package:engine/services.dart' show AwsCredentialChainHandle;
import 'package:meta/meta.dart';
import 'package:scribe/src/clients/cloud/aws/aws_credentials.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/values/clock.dart';

/// Finds the AWS credentials of this process, and renews them before they
/// expire.
///
/// It looks, in this order:
///
/// 1. at `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, with
///    `AWS_SESSION_TOKEN` when they are temporary;
/// 2. at the credentials endpoint of the container, which ECS, Fargate and
///    App Runner announce through `AWS_CONTAINER_CREDENTIALS_RELATIVE_URI`
///    or `AWS_CONTAINER_CREDENTIALS_FULL_URI`.
///
/// The second is what production uses: the role of the container, and no
/// key written anywhere. The chain runs in Rust (`scribe/core/services`),
/// the same for every language, with the checks of the endpoint address
/// the AWS SDKs apply. The instance metadata service of EC2 is not read,
/// so a server on a bare EC2 machine passes its keys through the variables
/// of the first source.
///
/// A caller keeps one chain for the life of the process and asks it for
/// credentials before each signature, since [current] answers from memory
/// until the set is about to expire.
///
/// ```dart
/// final chain = AwsCredentialChain();
/// final credentials = await chain.current();
/// final headers = const AwsSigner(region: 'eu-west-3', service: 'sqs').sign(
///   method: 'POST',
///   uri: uri,
///   headers: {'content-type': 'application/x-amz-json-1.0'},
///   payloadHash: AwsSigner.hash(body),
///   credentials: credentials,
///   at: Clock.now(),
/// );
/// ```
final class AwsCredentialChain {
  /// A chain reading [environment], calling endpoints through [client].
  AwsCredentialChain({Map<String, String>? environment, CloudClient? client})
    : this._(environment ?? Platform.environment, client ?? CloudClient());

  /// A chain over [environment] that calls through [_client].
  AwsCredentialChain._(Map<String, String> environment, this._client)
    : _chain = AwsCredentialChainHandle(environment, _client.engine);

  /// How long before their expiration credentials are renewed.
  ///
  /// The endpoint hands out new credentials well before the old ones expire,
  /// so asking five minutes early never meets the same set twice.
  static const Duration renewal = Duration(minutes: 5);

  /// The client that calls the credentials endpoint of the container.
  final CloudClient _client;

  /// The chain in Rust.
  final AwsCredentialChainHandle _chain;

  /// The chain in Rust, which the signed calls of an `AwsApi` read their
  /// credentials from.
  @internal
  AwsCredentialChainHandle get engine => _chain;

  /// Valid credentials, renewed when they are about to expire.
  ///
  /// Callers that arrive while a renewal is under way wait for that one
  /// instead of starting their own. Throws a [ConfigurationError] when no
  /// source holds credentials, and a [CloudUnavailable] when the endpoint of
  /// the container does not answer.
  Future<AwsCredentials> current() async {
    final set = await cloudCall(() => _chain.current(Clock.now()));
    return AwsCredentials(
      accessKeyId: set.accessKeyId,
      secretAccessKey: set.secretAccessKey,
      sessionToken: set.sessionToken,
      expiration: set.expiration,
    );
  }

  /// Releases the connections of the client.
  void close() => _client.close();
}
