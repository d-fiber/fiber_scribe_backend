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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/key/es256_key.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The key and the identifiers a project signs its calls to Apple with,
/// read from `APPLE_TEAM_ID`, `APPLE_KEY_ID` and `APPLE_PRIVATE_KEY`.
@immutable
final class AppleSigning {
  /// The key [key], named [keyId] at Apple, of the team [teamId].
  const AppleSigning({
    required this.teamId,
    required this.keyId,
    required this.key,
  });

  /// The 10-character identifier of the developer team at Apple.
  final String teamId;

  /// The 10-character identifier Apple gave the key.
  final String keyId;

  /// The private key of Sign in with Apple, from its `.p8` file.
  final Es256PrivateKey key;

  /// The key of Sign in with Apple in [environment], or null when none of
  /// `APPLE_TEAM_ID`, `APPLE_KEY_ID` and `APPLE_PRIVATE_KEY` is set.
  ///
  /// The key is read at startup so that a damaged `.p8` stops the server
  /// rather than a sign-in. Throws a [ConfigurationError], quoting no
  /// value, when only some of the three are set, or when
  /// `APPLE_PRIVATE_KEY` is not a PKCS #8 key on P-256.
  static AppleSigning? fromEnvironment(Environment environment) {
    const names = ['APPLE_TEAM_ID', 'APPLE_KEY_ID', 'APPLE_PRIVATE_KEY'];
    final values = [
      for (final name in names) environment.get<String?>(name)?.trim(),
    ];
    if (values.every((value) => value == null || value.isEmpty)) return null;
    for (final (index, value) in values.indexed) {
      if (value == null || value.isEmpty) {
        throw ConfigurationError.invalid(
          names[index],
          'set along with APPLE_TEAM_ID, APPLE_KEY_ID and APPLE_PRIVATE_KEY',
        );
      }
    }
    try {
      return AppleSigning(
        teamId: values[0]!,
        keyId: values[1]!,
        key: Es256PrivateKey.fromPem(values[2]!),
      );
    } on FormatException {
      throw ConfigurationError.invalid(
        'APPLE_PRIVATE_KEY',
        'the PEM of the .p8 key of Sign in with Apple',
      );
    }
  }
}
