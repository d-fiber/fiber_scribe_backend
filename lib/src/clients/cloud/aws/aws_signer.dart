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
import 'package:scribe/src/clients/cloud/aws/aws_credentials.dart';
import 'package:scribe/src/clients/cloud/signing/signed_time.dart';

/// Signs a request for one AWS service in one region, with Signature
/// Version 4.
///
/// AWS refuses any call that does not carry this signature, and the SDKs
/// that compute it are not available in Dart, so the brokers and the stores
/// that talk to SQS or S3 sign their requests with this class.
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
  static String hash(List<int> bytes) => sha256.convert(bytes).toString();

  /// The hash of an empty payload.
  static final String emptyHash = hash(const []);

  /// The headers that sign a request of [method] to [uri].
  ///
  /// The answer holds [headers], `x-amz-date`, `x-amz-security-token` for
  /// temporary [credentials], and `authorization`. The `host` header is
  /// signed as the HTTP client sends it, the host followed by the port when
  /// the port is not the default one, and is not part of the answer.
  Map<String, String> sign({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    required String payloadHash,
    required AwsCredentials credentials,
    required DateTime at,
  }) {
    final time = basicIsoTimestamp(at);
    final signed = <String, String>{
      for (final MapEntry(:key, :value) in headers.entries)
        key.toLowerCase(): _trim(value),
      'host': _host(uri),
      'x-amz-date': time,
      if (credentials.sessionToken case final token?)
        'x-amz-security-token': token,
    };
    final names = signed.keys.toList()..sort();
    final signature = _signature(
      method: method,
      uri: uri,
      headers: signed,
      payloadHash: payloadHash,
      credentials: credentials,
      time: time,
    );
    return {
      ...{for (final name in names) name: signed[name]!}..remove('host'),
      'authorization':
          'AWS4-HMAC-SHA256 Credential=${credentials.accessKeyId}/${_scope(time)}, '
          'SignedHeaders=${names.join(';')}, Signature=$signature',
    };
  }

  /// [uri] with the query that lets anyone holding it send [method] to it
  /// until [expires] has passed, without credentials of their own.
  ///
  /// Only `host` is signed, and the payload is not, so the address works
  /// from a browser. AWS accepts at most seven days.
  Uri presign({
    required String method,
    required Uri uri,
    required AwsCredentials credentials,
    required DateTime at,
    required Duration expires,
  }) {
    checkPresignedLifetime(expires);
    final time = basicIsoTimestamp(at);
    final query = <String, String>{
      ...uri.queryParameters,
      'X-Amz-Algorithm': 'AWS4-HMAC-SHA256',
      'X-Amz-Credential': '${credentials.accessKeyId}/${_scope(time)}',
      'X-Amz-Date': time,
      'X-Amz-Expires': '${expires.inSeconds}',
      'X-Amz-SignedHeaders': 'host',
      if (credentials.sessionToken case final token?)
        'X-Amz-Security-Token': token,
    };
    final unsigned = uri.replace(queryParameters: query);
    final signature = _signature(
      method: method,
      uri: unsigned,
      headers: {'host': _host(uri)},
      payloadHash: 'UNSIGNED-PAYLOAD',
      credentials: credentials,
      time: time,
    );
    final pairs = [
      for (final MapEntry(:key, :value) in query.entries)
        '${encode(key)}=${encode(value)}',
      'X-Amz-Signature=$signature',
    ];
    final base = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
    );
    return Uri.parse('$base?${pairs.join('&')}');
  }

  /// The hexadecimal signature of a request, from its canonical form and
  /// the key derived from [credentials] for the day, [region] and [service].
  String _signature({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    required String payloadHash,
    required AwsCredentials credentials,
    required String time,
  }) {
    final day = time.substring(0, 8);
    final names = headers.keys.toList()..sort();
    final canonical = [
      method.toUpperCase(),
      _canonicalPath(uri),
      _canonicalQuery(uri),
      for (final name in names) '$name:${headers[name]}',
      '',
      names.join(';'),
      payloadHash,
    ].join('\n');
    final toSign = [
      'AWS4-HMAC-SHA256',
      time,
      _scope(time),
      hash(utf8.encode(canonical)),
    ].join('\n');
    final key = _signingKey(credentials.secretAccessKey, day);
    return Hmac(sha256, key).convert(utf8.encode(toSign)).toString();
  }

  /// The signing keys derived lately, by day, region, service and secret.
  ///
  /// Deriving one takes four HMACs, about 15 µs, and every call of the same
  /// day, region and service signs with the same key; the table is emptied
  /// once it holds [_keyLimit] keys, which a rotation of credentials or a
  /// change of day reaches only slowly.
  static final Map<(String, String, String, String), List<int>> _keys = {};

  /// How many signing keys [_keys] holds before it is emptied, 32.
  static const int _keyLimit = 32;

  /// The key that signs, on [day], the requests of [region] and [service]
  /// made with [secret], derived as Signature Version 4 says.
  List<int> _signingKey(String secret, String day) {
    final scope = (secret, day, region, service);
    if (_keys[scope] case final key?) return key;
    var key = _hmac(utf8.encode('AWS4$secret'), day);
    for (final part in [region, service, 'aws4_request']) {
      key = _hmac(key, part);
    }
    if (_keys.length >= _keyLimit) _keys.clear();
    return _keys[scope] = key;
  }

  /// The credential scope of a request signed at [time], the day, the
  /// region, the service and `aws4_request` joined by slashes.
  String _scope(String time) =>
      '${time.substring(0, 8)}/$region/$service/aws4_request';

  /// The `host` header of [uri] as the HTTP client sends it, with the port
  /// only when it is not the default one of the scheme.
  static String _host(Uri uri) => uri.hasPort && !_isDefaultPort(uri)
      ? '${uri.host}:${uri.port}'
      : uri.host;

  /// [value] encoded as the canonical request wants it: every byte but the
  /// unreserved characters of RFC 3986 becomes `%XX` in capitals.
  ///
  /// ```dart
  /// AwsSigner.encode('a b/c'); // 'a%20b%2Fc'
  /// ```
  static String encode(String value) {
    final out = StringBuffer();
    for (final byte in utf8.encode(value)) {
      if (_isUnreserved(byte)) {
        out.writeCharCode(byte);
      } else {
        out.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return out.toString();
  }

  /// The path of [uri] in the canonical request, each segment encoded once,
  /// or twice when [encodePathTwice] is set, and `/` for an empty path.
  String _canonicalPath(Uri uri) {
    if (uri.pathSegments.isEmpty) return '/';
    final segments = uri.pathSegments.map(
      (segment) => encodePathTwice ? encode(encode(segment)) : encode(segment),
    );
    return '/${segments.join('/')}';
  }

  /// The query of [uri] in the canonical request, each name and value
  /// encoded, sorted by name then by value.
  static String _canonicalQuery(Uri uri) {
    final pairs =
        [
          for (final MapEntry(:key, :value) in uri.queryParametersAll.entries)
            for (final item in value) (encode(key), encode(item)),
        ]..sort((a, b) {
          final byName = a.$1.compareTo(b.$1);
          return byName != 0 ? byName : a.$2.compareTo(b.$2);
        });
    return pairs.map((pair) => '${pair.$1}=${pair.$2}').join('&');
  }

  /// The HMAC-SHA256 of [data] under [key], as bytes.
  static List<int> _hmac(List<int> key, String data) =>
      Hmac(sha256, key).convert(utf8.encode(data)).bytes;

  /// [value] without its outer spaces and with each run of inner spaces
  /// reduced to one, as a signed header value must be.
  ///
  /// A value already in that form, as nearly every header is, is returned
  /// without a regular expression, which a binary compiled ahead of time
  /// interprets.
  static String _trim(String value) {
    final trimmed = value.trim();
    return trimmed.contains('  ') ? trimmed.replaceAll(_spaces, ' ') : trimmed;
  }

  /// A run of spaces, which a signed header value holds as one.
  static final RegExp _spaces = RegExp(' +');

  /// Whether [uri] names the default port of its scheme, 443 for https and
  /// 80 for http.
  static bool _isDefaultPort(Uri uri) =>
      (uri.scheme == 'https' && uri.port == 443) ||
      (uri.scheme == 'http' && uri.port == 80);

  /// Whether [byte] is an unreserved character of RFC 3986, a letter, a
  /// digit, `-`, `.`, `_` or `~`.
  static bool _isUnreserved(int byte) =>
      (byte >= 0x41 && byte <= 0x5A) ||
      (byte >= 0x61 && byte <= 0x7A) ||
      (byte >= 0x30 && byte <= 0x39) ||
      byte == 0x2D ||
      byte == 0x2E ||
      byte == 0x5F ||
      byte == 0x7E;
}
