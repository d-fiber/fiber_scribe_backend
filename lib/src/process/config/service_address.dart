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

import 'package:scribe/src/types/errors/programming_error.dart';

/// The user and the password an address carries before its host, each
/// decoded, and null when absent.
typedef ServiceCredentials = ({String? user, String? password});

/// An address of a service read from an environment variable, such as
/// `VALKEY_URL`, with the readings every such address shares.
///
/// `DATABASE_URL`, `MAIL_URL`, `SMS_URL`, `QUEUE_URL` and `BUCKET_URL` are
/// read by the kit instead, through `configuredAddress` in
/// `kit_address.dart`, so that every language reads them the same way.
///
/// Each service parses its own scheme and its own parameters, but they all
/// carry their credentials the same way, `user:password@host`, and bound
/// their numeric parameters the same way. Reading both here gives one
/// decoding and one wording of the refusal, a [ConfigurationError] that
/// names the variable and never quotes the value.
///
/// ```dart
/// final address = ServiceAddress(Uri.parse('valkey://:s%3Acret@cache:6379?pool=8'));
/// address.credentials; // (user: null, password: 's:cret')
/// address.boundedParameter('VALKEY_URL', 'pool', 4, min: 1, max: 64); // 8
/// ```
extension type const ServiceAddress(Uri uri) {
  /// The user and the password before the host, decoded.
  ///
  /// The password is everything after the first colon, so it may itself
  /// hold a colon; an empty user reads as null, as in `:password@host`.
  ServiceCredentials get credentials {
    final info = uri.userInfo;
    if (info.isEmpty) return (user: null, password: null);
    final colon = info.indexOf(':');
    final user = colon < 0 ? info : info.substring(0, colon);
    return (
      user: user.isEmpty ? null : Uri.decodeComponent(user),
      password: colon < 0
          ? null
          : Uri.decodeComponent(info.substring(colon + 1)),
    );
  }

  /// The whole number of the query parameter [name], or [fallback] when it
  /// is absent.
  ///
  /// Throws a [ConfigurationError] naming [variable], the variable the
  /// address comes from, when the value is not a whole number from [min]
  /// to [max], both included.
  int boundedParameter(
    String variable,
    String name,
    int fallback, {
    required int min,
    required int max,
  }) {
    final raw = uri.queryParameters[name];
    if (raw == null) return fallback;
    final value = int.tryParse(raw);
    if (value == null || value < min || value > max) {
      throw ConfigurationError.invalid(variable, 'a $name from $min to $max');
    }
    return value;
  }
}

/// A TLS context that trusts only the certificate authority of [pem], the
/// value of the environment variable [variable].
///
/// A managed Valkey or Postgres signs its certificate with an authority of
/// its own, which the system store does not hold; the server trusts that
/// authority and no other.
///
/// Throws a [ConfigurationError] naming [variable] when [pem] is not a PEM
/// certificate.
///
/// ```dart
/// final context = trustingPem(pem, variable: 'DATABASE_CA_CERT');
/// ```
SecurityContext trustingPem(String pem, {required String variable}) {
  try {
    return SecurityContext()..setTrustedCertificatesBytes(utf8.encode(pem));
  } on TlsException {
    throw ConfigurationError.invalid(variable, 'a PEM certificate');
  }
}
