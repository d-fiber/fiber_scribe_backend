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

import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base32.dart';
import 'package:scribe/src/http/auth/same_secret.dart';

/// The time-based one-time codes of an authenticator app (RFC 6238): six
/// digits, renewed every thirty seconds, computed with HMAC-SHA1 from a
/// secret the app and the server share.
///
/// These are the parameters every app reads from a QR code without asking,
/// Google Authenticator, Authy, 1Password and the others; a longer code or
/// another hash would not be read by all of them. A code is accepted for
/// the step it belongs to and the steps just before and after, so a clock
/// that drifts by thirty seconds still works.
///
/// ```dart
/// final secret = Totp.newSecret();
/// final code = Totp.codeAt(secret, Totp.stepAt(DateTime.now()));
/// Totp.matchingStep(secret, code, DateTime.now()); // the step
/// ```
abstract final class Totp {
  /// How long a code lasts.
  static const Duration period = Duration(seconds: 30);

  /// The steps around the current one that are accepted too.
  static const int window = 1;

  /// The source of the secrets.
  static final Random _random = Random.secure();

  /// A new secret of 20 random bytes, the length of an HMAC-SHA1 key.
  static List<int> newSecret() =>
      List.generate(20, (_) => _random.nextInt(256));

  /// The step [at] falls in: the number of periods since the epoch.
  static int stepAt(DateTime at) =>
      at.millisecondsSinceEpoch ~/ period.inMilliseconds;

  /// The code of six digits that [secret] gives for [step].
  ///
  /// ```dart
  /// Totp.codeAt(utf8.encode('12345678901234567890'), 1); // 287082
  /// ```
  static String codeAt(List<int> secret, int step) {
    final counter = List.generate(
      8,
      (index) => (step >> (56 - 8 * index)) & 0xff,
    );
    final hash = Hmac(sha1, secret).convert(counter).bytes;
    final offset = hash.last & 0x0f;
    final binary =
        ((hash[offset] & 0x7f) << 24) |
        (hash[offset + 1] << 16) |
        (hash[offset + 2] << 8) |
        hash[offset + 3];
    return (binary % 1000000).toString().padLeft(6, '0');
  }

  /// The step whose code [code] is, among the steps within [window] of
  /// [now], or null when it is none of them.
  ///
  /// Every candidate is compared in constant time, and all of them are,
  /// so the time taken says nothing of which one matched.
  static int? matchingStep(List<int> secret, String code, DateTime now) {
    if (!RegExp(r'^\d{6}$').hasMatch(code)) return null;
    final current = stepAt(now);
    int? found;
    for (var step = current - window; step <= current + window; step++) {
      if (sameSecret(codeAt(secret, step), code)) found ??= step;
    }
    return found;
  }

  /// The address an authenticator app reads from a QR code, naming the
  /// account [label] at [issuer].
  ///
  /// ```dart
  /// Totp.uri(secret, issuer: 'Fiber', label: 'ada@example.com');
  /// // otpauth://totp/Fiber:ada%40example.com?secret=...&issuer=Fiber&...
  /// ```
  static Uri uri(
    List<int> secret, {
    required String issuer,
    required String label,
  }) => Uri(
    scheme: 'otpauth',
    host: 'totp',
    path: '/${Uri.encodeComponent(issuer)}:${Uri.encodeComponent(label)}',
    queryParameters: {
      'secret': encodeBase32(secret),
      'issuer': issuer,
      'algorithm': 'SHA1',
      'digits': '6',
      'period': '${period.inSeconds}',
    },
  );
}
