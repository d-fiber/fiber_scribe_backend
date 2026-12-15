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
import 'package:fiber_scribe_backend/src/capabilities/security/auth/crypto/encoding/base64_url.dart';

import 'fake_apple.dart';
import 'test_rsa.dart';

/// The key identifier of the RSA key [FakeOpenId] publishes.
const String openIdRsaKey = 'rsa-key';

/// The key identifier of the P-256 key [FakeOpenId] publishes.
const String openIdEcKey = 'ec-key';

/// The JSON Web Key of the public half of [testP256Pem], under [keyId].
Map<String, Object?> testEcJwk(String keyId) => {
  'kty': 'EC',
  'crv': 'P-256',
  'kid': keyId,
  'use': 'sig',
  'x': encodeBase64Url(hexBytes(testP256Public.substring(2, 66))),
  'y': encodeBase64Url(hexBytes(testP256Public.substring(66))),
};

/// A token of [claims] under [header], signed ES256 with [testP256Pem].
String signEs256Token(
  Map<String, Object?> claims, {
  Map<String, Object?> header = const {'alg': 'ES256', 'kid': openIdEcKey},
}) {
  final input =
      '${encodeBase64Url(utf8.encode(jsonEncode(header)))}.'
      '${encodeBase64Url(utf8.encode(jsonEncode(claims)))}';
  final signature = Es256PrivateKey.fromPem(
    testP256Pem,
  ).sign(utf8.encode(input));
  return '$input.${encodeBase64Url(signature)}';
}

/// A local OpenID Connect provider: its discovery document under
/// `/realms/staff`, and a key set with the RSA test key and the P-256 test
/// key.
///
/// A test changes what the document says with [issuer], [jwksUri] and
/// [algorithms], and counts the fetches of each.
final class FakeOpenId {
  /// The provider served by [_server].
  FakeOpenId._(this._server);

  /// Starts the provider on a free port of the loopback interface.
  static Future<FakeOpenId> start() async {
    final provider = FakeOpenId._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    provider._server.listen(provider._answer);
    return provider;
  }

  /// The server that answers the document and the keys.
  final HttpServer _server;

  /// The issuer the document names, the real one unless a test changes
  /// it.
  late String issuer = realIssuer;

  /// The key set the document names, the real one unless a test changes
  /// it.
  late String jwksUri = '$realIssuer/keys';

  /// The algorithms the document announces for identity tokens.
  List<String> algorithms = const ['RS256', 'ES256'];

  /// The keys the key set serves.
  List<Map<String, Object?>> keys = [
    testJwk(openIdRsaKey),
    testEcJwk(openIdEcKey),
  ];

  /// How many times the discovery document was fetched.
  int discoveries = 0;

  /// How many times the key set was fetched.
  int keyFetches = 0;

  /// The issuer this provider really is.
  String get realIssuer => 'http://127.0.0.1:${_server.port}/realms/staff';

  /// Answers [request]: the document, the keys, or a 404.
  Future<void> _answer(HttpRequest request) async {
    final response = request.response..headers.set('cache-control', 'public, max-age=3600');
    switch (request.uri.path) {
      case '/realms/staff/.well-known/openid-configuration':
        discoveries++;
        response.write(
          jsonEncode({
            'issuer': issuer,
            'jwks_uri': jwksUri,
            'id_token_signing_alg_values_supported': algorithms,
          }),
        );
      case '/realms/staff/keys':
        keyFetches++;
        response.write(jsonEncode({'keys': keys}));
      default:
        response.statusCode = HttpStatus.notFound;
    }
    await response.close();
  }

  /// Stops the provider.
  Future<void> close() => _server.close(force: true);
}
