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
import 'dart:typed_data';

import 'package:fiber_scribe_backend/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:pointycastle/export.dart';

/// A private key on P-256 made for the tests by `openssl genpkey`, in the
/// PKCS #8 PEM Apple hands out as a `.p8` file.
const String testP256Pem = '''
-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgHcg8kQ2+hqUy0tGG
jMKgE+pVgeuHx2IXhi82F6ncd1OhRANCAASgtitvs/84C0Q6rXG+bFZGyLyMvg3r
Fi/7QTHXAX1bFqr6o4DzNJXktnzUg3qCm5d/zgv9n4E9RlsgkW3pVdUU
-----END PRIVATE KEY-----
''';

/// The public point of [testP256Pem], uncompressed, as `openssl ec
/// -pubout -text` prints it.
const String testP256Public =
    '04a0b62b6fb3ff380b443aad71be6c5646c8bc8cbe0deb162ffb4131d7017d5b16'
    'aafaa380f33495e4b67cd4837a829b977fce0bfd9f813d465b20916de955d514';

/// Whether [signature], `r` then `s`, is the ES256 signature of [message]
/// by [testP256Pem].
bool verifiesWithTestP256(List<int> message, List<int> signature) {
  if (signature.length != 64) return false;
  final curve = ECCurve_secp256r1();
  final point = curve.curve.decodePoint([
    for (var i = 0; i < testP256Public.length; i += 2) int.parse(testP256Public.substring(i, i + 2), radix: 16),
  ]);
  BigInt read(List<int> bytes) => bytes.fold(
    BigInt.zero,
    (value, byte) => (value << 8) | BigInt.from(byte),
  );
  final verifier = ECDSASigner(SHA256Digest())..init(false, PublicKeyParameter(ECPublicKey(point, curve)));
  return verifier.verifySignature(
    Uint8List.fromList(message),
    ECSignature(read(signature.sublist(0, 32)), read(signature.sublist(32))),
  );
}

/// A call [FakeApple] received: the endpoint and its form.
typedef AppleCall = ({String endpoint, Map<String, String> form});

/// A local server answering for Apple's `token` and `revoke`.
final class FakeApple {
  /// The stand-in served by [_server].
  FakeApple._(this._server);

  /// Starts the server on a free port of the loopback interface.
  static Future<FakeApple> start() async {
    final apple = FakeApple._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    apple._server.listen(apple._answer);
    return apple;
  }

  /// The server.
  final HttpServer _server;

  /// The calls received, oldest first.
  final List<AppleCall> calls = [];

  /// The person the next grants are issued for.
  String subject = 'apple-person';

  /// The status `token` answers, 200 for a grant.
  int tokenStatus = 200;

  /// The status `revoke` answers.
  int revokeStatus = 200;

  /// The refresh token handed out for [code].
  static String refreshTokenOf(String code) => 'refresh-of-$code';

  /// The calls made to [endpoint].
  List<Map<String, String>> callsTo(String endpoint) => [
    for (final call in calls)
      if (call.endpoint == endpoint) call.form,
  ];

  /// The address under which `token` and `revoke` are served.
  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}/auth/');

  /// Stops the server.
  Future<void> close() => _server.close(force: true);

  /// Records [request] and answers it as Apple would.
  Future<void> _answer(HttpRequest request) async {
    final form = Uri.splitQueryString(
      await utf8.decoder.bind(request).join(),
    );
    final endpoint = request.uri.pathSegments.last;
    calls.add((endpoint: endpoint, form: form));
    final response = request.response;
    if (endpoint == 'revoke') {
      response.statusCode = revokeStatus;
    } else if (tokenStatus != 200) {
      response
        ..statusCode = tokenStatus
        ..write(jsonEncode({'error': 'invalid_grant'}));
    } else {
      final claims = encodeBase64Url(
        utf8.encode(jsonEncode({'sub': subject, 'aud': form['client_id']})),
      );
      response.write(
        jsonEncode({
          'access_token': 'access',
          'token_type': 'Bearer',
          'expires_in': 3600,
          'refresh_token': refreshTokenOf(form['code'] ?? ''),
          'id_token': 'e30.$claims.signature',
        }),
      );
    }
    await response.close();
  }
}
