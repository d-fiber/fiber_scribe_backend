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

import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';
import 'package:scribe/src/clients/cloud/http/renewing_value.dart';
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
/// and this class asks again a minute before the expiration it was given.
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
    : _host =
          metadataHost ??
          Platform.environment['GCE_METADATA_HOST'] ??
          'metadata.google.internal',
      _client = client ?? CloudClient();

  /// How long before its expiration a token is replaced.
  static const Duration renewal = Duration(minutes: 1);

  /// The host of the metadata server, without a scheme.
  final String _host;

  /// The client that calls the metadata server.
  final CloudClient _client;

  /// The access token, fetched again [renewal] before it expires.
  late final RenewingValue<String> _token = RenewingValue(
    _fetchToken,
    renewal: renewal,
  );

  /// The read of the email, kept once it succeeds and dropped when it fails
  /// so that the next call tries again.
  Future<String>? _email;

  /// A valid access token, to send as `Authorization: Bearer <token>`.
  ///
  /// Callers that arrive while a renewal is under way wait for that one.
  /// Throws a [CloudUnavailable] when the metadata server does not answer,
  /// which is the case anywhere but on Google Cloud.
  Future<String> token() => _token.current();

  /// The email of the account, which signs URLs and names it to IAM.
  ///
  /// Read once, then kept. Throws a [CloudUnavailable] when the metadata
  /// server does not answer.
  Future<String> email() async {
    final pending = _email ??= _read(
      'email',
    ).then((response) => response.trim());
    try {
      return await pending;
    } on Object {
      _email = null;
      rethrow;
    }
  }

  /// Releases the connections of the client.
  void close() => _client.close();

  /// Fetches a new token from the metadata server, with its expiration.
  Future<ExpiringValue<String>> _fetchToken() async {
    final body = jsonDecode(await _read('token')) as Map<String, Object?>;
    return (
      value: body['access_token']! as String,
      expiration: Clock.now().add(
        Duration(seconds: (body['expires_in']! as num).toInt()),
      ),
    );
  }

  /// The text of [entry] of the default service account on the metadata
  /// server, read with a five-second timeout.
  Future<String> _read(String entry) async {
    final response = await _client.send(
      'GET',
      Uri.http(
        _host,
        '/computeMetadata/v1/instance/service-accounts/default/$entry',
      ),
      headers: const {'metadata-flavor': 'Google'},
      timeout: const Duration(seconds: 5),
    );
    response.ensureSuccess('the Google metadata server');
    return utf8.decode(response.bytes);
  }
}
