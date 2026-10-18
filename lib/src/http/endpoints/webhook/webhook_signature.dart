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

/// How a webhook sender signs its requests, which a `Webhook` route checks
/// before it reads the body.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:scribe/src/http/auth/same_secret.dart';
import 'package:scribe/src/process/config/environment.dart';

/// The signature a webhook sender puts on each request, and the variable
/// that holds the secret it signs with.
///
/// Anyone can send a request to the address of a webhook; only the sender
/// knows the secret, so a signature computed over the body with that secret
/// is what tells its requests from the others. Each sender signs its own
/// way, so a `Webhook` route says which one with its `signature`, and scribe
/// checks it before the body is decoded: a request that fails is answered
/// `401`. The secret is never written in the code, only the name of the
/// variable of the `Environment` that holds it; without that variable, no
/// request passes.
///
/// The signature covers the body as UTF-8, which is the bytes the sender
/// sent for every JSON webhook; the comparison takes the same time
/// whatever the signature presented.
///
/// ```dart
/// @override
/// WebhookSignature get signature =>
///     const WebhookSignature.standard('RESEND_WEBHOOK_SECRET');
/// ```
sealed class WebhookSignature {
  /// A signature whose secret is in the variable [secret].
  const WebhookSignature._(this.secret);

  /// The Standard Webhooks signature, which Svix, Resend, Clerk and others
  /// send, with its secret in the variable [secret].
  const factory WebhookSignature.standard(String secret) = _StandardSignature;

  /// An HMAC-SHA256 of the body, in hexadecimal, in the header [header],
  /// with its secret in the variable [secret], for a sender of one's own.
  ///
  /// [id] names the header that identifies a delivery, the same on each
  /// retry of it, by which a second delivery is recognized; without it,
  /// nothing tells a retry from a new event, and none is skipped. The
  /// signature does not cover that header, so a retry is recognized by its
  /// identifier and its body together: a sender that changes the body of a
  /// retry, with an attempt counter for instance, has it handled again.
  const factory WebhookSignature.hmacSha256({
    required String header,
    required String secret,
    String? id,
  }) = _HmacSignature;

  /// The name of the variable of the `Environment` that holds the secret,
  /// such as `RESEND_WEBHOOK_SECRET`.
  final String secret;

  /// How old a signed timestamp may be, five minutes: a request replayed
  /// later carries a valid signature, and only its age stops it.
  static const maxAge = Duration(minutes: 5);

  /// How far in the future a signed timestamp may be, thirty seconds, which
  /// only covers the drift between two clocks.
  static const maxDrift = Duration(seconds: 30);

  /// Whether a request with [headers] could carry this signature: the
  /// variable [secret] is set and the headers the signature needs are
  /// there, checked before the body is read.
  bool presentIn(Map<String, String> headers) {
    return Environment.lookup<String>(secret) != null && _headersIn(headers);
  }

  /// Whether [headers] holds the headers this signature needs.
  bool _headersIn(Map<String, String> headers);

  /// Whether a request with [headers] and [body] carries this signature,
  /// checked at [now]; false without the variable [secret].
  bool verifies(Map<String, String> headers, String body, DateTime now) {
    final key = Environment.lookup<String>(secret);
    if (key == null) return false;
    return _verifies(key, headers, body, now);
  }

  /// The identifier of the delivery [headers] carry, the same on each
  /// retry of it, or null when this signature has none.
  String? deliveryOf(Map<String, String> headers);

  /// Whether this signature covers the identifier of [deliveryOf], so that
  /// nobody but the sender can choose it.
  ///
  /// When it does not, anyone holding one signed body could send it again
  /// under the identifier of a later delivery, which would then be taken
  /// as already handled and dropped; `Webhook` therefore keys such a
  /// delivery on its identifier and its body together.
  bool get signsDelivery;

  /// Whether [headers] and [body] carry this signature made with [key].
  bool _verifies(
    String key,
    Map<String, String> headers,
    String body,
    DateTime now,
  );
}

/// The Standard Webhooks signature.
///
/// The sender writes `webhook-id`, `webhook-timestamp`, in seconds since
/// the epoch, and `webhook-signature`, a space-separated list of `v1,`
/// followed by the base64 HMAC-SHA256 of `<id>.<timestamp>.<body>`; one
/// matching entry is enough, which lets a sender roll its secret. The key
/// is the base64 after the `whsec_` prefix of the secret. A timestamp older
/// than [WebhookSignature.maxAge], or ahead by more than
/// [WebhookSignature.maxDrift], is refused.
final class _StandardSignature extends WebhookSignature {
  /// The Standard Webhooks signature with its secret in [secret].
  const _StandardSignature(super.secret) : super._();

  @override
  String? deliveryOf(Map<String, String> headers) => headers['webhook-id'];

  @override
  bool get signsDelivery => true;

  @override
  bool _headersIn(Map<String, String> headers) =>
      headers.containsKey('webhook-id') &&
      headers.containsKey('webhook-timestamp') &&
      headers.containsKey('webhook-signature');

  @override
  bool _verifies(
    String key,
    Map<String, String> headers,
    String body,
    DateTime now,
  ) {
    final id = headers['webhook-id'];
    final timestamp = int.tryParse(headers['webhook-timestamp'] ?? '');
    final signatures = headers['webhook-signature'];
    if (id == null || timestamp == null || signatures == null) return false;
    final nowSeconds = now.millisecondsSinceEpoch ~/ 1000;
    if (nowSeconds - timestamp > WebhookSignature.maxAge.inSeconds ||
        timestamp - nowSeconds > WebhookSignature.maxDrift.inSeconds) {
      return false;
    }
    final List<int> keyBytes;
    try {
      keyBytes = base64.decode(
        key.startsWith('whsec_') ? key.substring(6) : key,
      );
    } on FormatException {
      return false;
    }
    final expected = base64.encode(
      Hmac(sha256, keyBytes).convert(utf8.encode('$id.$timestamp.$body')).bytes,
    );
    var matches = false;
    for (final entry in signatures.split(' ')) {
      if (entry.startsWith('v1,') && sameSecret(expected, entry.substring(3))) {
        matches = true;
      }
    }
    return matches;
  }
}

/// An HMAC-SHA256 of the body in hexadecimal, in a header of its own.
///
/// The header holds the 64 hexadecimal characters, in either case,
/// optionally after `sha256=`; the key is the secret as UTF-8. This form
/// carries no timestamp, so it does not stop a replay.
final class _HmacSignature extends WebhookSignature {
  /// The signature in [header], with its secret in [secret].
  const _HmacSignature({required this.header, required String secret, this.id})
    : super._(secret);

  /// The header that holds the signature, such as `x-signature`.
  final String header;

  /// The header that identifies a delivery, or null when there is none.
  final String? id;

  @override
  bool get signsDelivery => false;

  @override
  bool _headersIn(Map<String, String> headers) => headers.containsKey(header);

  @override
  String? deliveryOf(Map<String, String> headers) {
    final name = id;
    return name == null ? null : headers[name];
  }

  @override
  bool _verifies(
    String key,
    Map<String, String> headers,
    String body,
    DateTime now,
  ) {
    final presented = headers[header];
    if (presented == null) return false;
    final hex = presented.startsWith('sha256=')
        ? presented.substring(7)
        : presented;
    final expected = Hmac(
      sha256,
      utf8.encode(key),
    ).convert(utf8.encode(body)).toString();
    return sameSecret(expected, hex.toLowerCase());
  }
}
