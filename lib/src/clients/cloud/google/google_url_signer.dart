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

import 'package:crypto/crypto.dart';
import 'package:scribe/src/clients/cloud/google/google_service_account.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/signing/signed_time.dart';

/// Signs Cloud Storage URLs with the service account of the container,
/// without a key file.
///
/// The signature is Google's V4 scheme. The private key never leaves
/// Google: the string to sign is sent to the `signBlob` method of the IAM
/// Credentials API, which signs it with a key Google holds for the account.
/// The account needs the role `roles/iam.serviceAccountTokenCreator` on
/// itself for that call.
///
/// A caller keeps one signer next to the account, and asks it for a read
/// address each time a client must download an object directly.
///
/// ```dart
/// final signer = GoogleUrlSigner(GoogleServiceAccount());
/// final address = await signer.signGet(
///   bucket: 'fiber-files',
///   object: 'avatars/42.png',
///   at: Clock.now(),
///   expires: const Duration(minutes: 15),
/// );
/// ```
final class GoogleUrlSigner {
  /// A signer for the given account, calling IAM through [client].
  GoogleUrlSigner(this._account, {CloudClient? client})
    : _client = client ?? CloudClient();

  /// The host signed URLs point at.
  static const String host = 'storage.googleapis.com';

  /// The account whose email names the signer and whose token pays for the
  /// call to IAM.
  final GoogleServiceAccount _account;

  /// The client that calls the IAM Credentials API.
  final CloudClient _client;

  /// The address that lets anyone holding it read [object] of [bucket]
  /// until [expires] has passed.
  ///
  /// Google accepts at most seven days.
  Future<Uri> signGet({
    required String bucket,
    required String object,
    required DateTime at,
    required Duration expires,
  }) async {
    final email = await _account.email();
    final request = canonicalRequest(
      bucket: bucket,
      object: object,
      email: email,
      at: at,
      expires: expires,
    );
    final signature = await _signBlob(email, stringToSign(request, at));
    return Uri.parse(
      'https://$host${request.path}?${request.query}&X-Goog-Signature=$signature',
    );
  }

  /// The canonical request of a GET of [object] in [bucket], signed by
  /// [email].
  ///
  /// Throws an [ArgumentError] when [expires] is not from one second to
  /// seven days.
  static GoogleCanonicalRequest canonicalRequest({
    required String bucket,
    required String object,
    required String email,
    required DateTime at,
    required Duration expires,
  }) {
    checkPresignedLifetime(expires);
    final time = basicIsoTimestamp(at);
    final path = '/$bucket/${object.split('/').map(_encode).join('/')}';
    final query = [
      'X-Goog-Algorithm=GOOG4-RSA-SHA256',
      'X-Goog-Credential=${_encode('$email/${_scope(time)}')}',
      'X-Goog-Date=$time',
      'X-Goog-Expires=${expires.inSeconds}',
      'X-Goog-SignedHeaders=host',
    ].join('&');
    return GoogleCanonicalRequest(
      path,
      query,
      'GET\n$path\n$query\nhost:$host\n\nhost\nUNSIGNED-PAYLOAD',
    );
  }

  /// The string the account signs for [request], made at [at].
  static String stringToSign(GoogleCanonicalRequest request, DateTime at) {
    final time = basicIsoTimestamp(at);
    return [
      'GOOG4-RSA-SHA256',
      time,
      _scope(time),
      sha256.convert(utf8.encode(request.text)).toString(),
    ].join('\n');
  }

  /// Releases the connections of the client.
  void close() => _client.close();

  /// The signature of [text] by the account [email], in lowercase
  /// hexadecimal, as `signBlob` returns it once decoded.
  Future<String> _signBlob(String email, String text) async {
    final response = await _client.send(
      'POST',
      Uri.https(
        'iamcredentials.googleapis.com',
        '/v1/projects/-/serviceAccounts/$email:signBlob',
      ),
      headers: {
        'authorization': 'Bearer ${await _account.token()}',
        'content-type': 'application/json',
      },
      body: utf8.encode(
        jsonEncode({'payload': base64.encode(utf8.encode(text))}),
      ),
    );
    response.ensureSuccess('IAM signBlob');
    final body = response.json! as Map<String, Object?>;
    final signed = base64.decode(body['signedBlob']! as String);
    return [
      for (final byte in signed) byte.toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  /// The credential scope of a request signed at [time], the day followed
  /// by `/auto/storage/goog4_request`.
  static String _scope(String time) =>
      '${time.substring(0, 8)}/auto/storage/goog4_request';

  /// [value] percent-encoded as the V4 scheme wants it, with spaces as
  /// `%20`, `~` left as is and `*` as `%2A`.
  static String _encode(String value) => Uri.encodeQueryComponent(
    value,
  ).replaceAll('+', '%20').replaceAll('%7E', '~').replaceAll('*', '%2A');
}

/// The canonical request of a signed URL: its path, its query before the
/// signature, and the text whose hash is signed.
final class GoogleCanonicalRequest {
  /// A request of [path] and [query], whose canonical form is [text].
  const GoogleCanonicalRequest(this.path, this.query, this.text);

  /// The encoded path, `/<bucket>/<object>`.
  final String path;

  /// The query, without the signature.
  final String query;

  /// The canonical request, as hashed into the string to sign.
  final String text;
}
