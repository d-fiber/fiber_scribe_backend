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

import 'package:engine/services.dart' show GoogleSignedApi;
import 'package:meta/meta.dart';
import 'package:scribe/src/clients/cloud/google/google_service_account.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The HTTP API of one Google service, every call carrying the access
/// token of the service account, or no token against an emulator.
///
/// Pub/Sub and Cloud Storage both call Google the same way: the container's
/// token in production, nothing against the local emulator, which accepts
/// any call. This class decides once, from the emulator it is given, where the calls go
/// and whether they carry a token, so a driver only builds its requests.
///
/// ```dart
/// final api = GoogleApi(host: 'pubsub.googleapis.com', path: '/v1/projects/p');
/// final response = await api.send('GET', api.at('topics'));
/// ```
final class GoogleApi {
  /// The API at [host] under [path], or at [emulator] under the same path,
  /// with the token of [account] unless it is an emulator.
  GoogleApi({
    required String host,
    required String path,
    String? emulator,
    GoogleServiceAccount? account,
    CloudClient? client,
  }) : this._(
         emulator == null
             ? Uri.https(host, path)
             : Uri.parse('http://$emulator$path'),
         emulator == null ? account ?? GoogleServiceAccount() : null,
         client ?? CloudClient(),
       );

  /// The API at [root], with the token of [account], through [client].
  GoogleApi._(this.root, this.account, this.client)
    : _api = GoogleSignedApi(client.engine, account?.engine);

  /// Where the calls go, such as `https://pubsub.googleapis.com/v1/projects/p`.
  final Uri root;

  /// The account whose token the calls carry, or null against an emulator.
  final GoogleServiceAccount? account;

  /// The client that sends every call.
  final CloudClient client;

  /// The API in Rust, which adds the token and sends each call.
  final GoogleSignedApi _api;

  /// The API in Rust, which the object store of Cloud Storage sends its
  /// calls through.
  @internal
  GoogleSignedApi get engine => _api;

  /// The address of [path] under [root].
  Uri at(String path) => root.replace(
    path: root.path.endsWith('/') ? '${root.path}$path' : '${root.path}/$path',
  );

  /// The response to [method] on [uri] with [body] of [contentType], read
  /// up to [maxBytes] or the limit of the client, carrying the token of the
  /// account.
  ///
  /// Throws a `CloudUnavailable` when the service or the metadata server
  /// cannot be reached, and a `CloudRefusal` when the answer is larger than
  /// allowed.
  Future<CloudResponse> send(
    String method,
    Uri uri, {
    String? contentType,
    List<int>? body,
    int? maxBytes,
  }) async {
    final answer = await cloudCall(
      () => _api.send(
        method,
        uri,
        now: Clock.now(),
        contentType: contentType,
        headers: traceHeaders(const {}),
        body: body,
        maxBytes: maxBytes,
      ),
    );
    return CloudResponse(answer.status, answer.headers, answer.body);
  }

  /// Releases the connections of the client and of the account.
  void close() {
    client.close();
    account?.close();
  }
}
