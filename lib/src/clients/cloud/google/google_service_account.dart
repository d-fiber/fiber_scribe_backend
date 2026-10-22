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

import 'package:engine/services.dart' show GoogleMetadataAccount;
import 'package:meta/meta.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The service account the container runs as on Google Cloud: its OAuth
/// access token, and its email.
///
/// Every call to a Google API needs a bearer token, and a signed Cloud
/// Storage address needs the email of the account. Both come from the
/// metadata server, which Cloud Run, GKE and Compute Engine all serve, so no
/// key file is ever written.
///
/// The metadata server renews the token on its own well before it expires,
/// and this class asks again a minute before the expiration it was given;
/// the reading and the renewal run in Rust (`scribe/core/services`), the
/// same for every language.
/// The email is read once and kept. Anywhere but on Google Cloud, both calls
/// throw a [CloudUnavailable].
///
/// A caller keeps one account for the life of the process and asks it for a
/// token before each call.
///
/// ```dart
/// final account = GoogleServiceAccount();
/// final response = await client.send(
///   'GET',
///   Uri.https('pubsub.googleapis.com', '/v1/projects/fiber/topics'),
///   headers: {'authorization': 'Bearer ${await account.token()}'},
/// );
/// ```
final class GoogleServiceAccount {
  /// The account read from the metadata server, through [client].
  ///
  /// [metadataHost] defaults to `GCE_METADATA_HOST` when set, which is how
  /// the Google libraries are pointed at a local stand-in, and to
  /// `metadata.google.internal` otherwise.
  GoogleServiceAccount({String? metadataHost, CloudClient? client})
    : this._(
        metadataHost ??
            Platform.environment['GCE_METADATA_HOST'] ??
            'metadata.google.internal',
        client ?? CloudClient(),
      );

  /// The account of the metadata server at [host], called through
  /// [_client].
  GoogleServiceAccount._(String host, this._client)
    : _account = GoogleMetadataAccount(_client.engine, host: host);

  /// How long before its expiration the token is renewed.
  static const Duration renewal = Duration(minutes: 1);

  /// The client that calls the metadata server.
  final CloudClient _client;

  /// The account in Rust.
  final GoogleMetadataAccount _account;

  /// The account in Rust, whose token the calls of a `GoogleApi` carry.
  @internal
  GoogleMetadataAccount get engine => _account;

  /// A valid access token, renewed shortly before it expires.
  ///
  /// Throws a [CloudUnavailable] when the metadata server cannot be
  /// reached.
  Future<String> token() => cloudCall(() => _account.token(Clock.now()));

  /// The email of the account, read once; a failed read is tried again at
  /// the next call.
  ///
  /// Throws a [CloudUnavailable] when the metadata server cannot be
  /// reached.
  Future<String> email() => cloudCall(_account.email);

  /// Releases the connections of the client.
  void close() => _client.close();
}
