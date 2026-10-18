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

import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/webauthn/webauthn.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';

/// What a client sends back from a passkey, in the JSON form of
/// `PublicKeyCredential.toJSON()`: the credential, the client data, and
/// either the attestation of a new passkey or the signature of a sign-in.
///
/// Every field is base64url, with or without padding, and is bounded
/// before it is decoded.
///
/// ```dart
/// final response = PasskeyResponse.read(body);
/// response?.clientData; // the bytes the browser wrote
/// ```
@immutable
final class PasskeyResponse {
  /// A response of the credential [id].
  const PasskeyResponse._({
    required this.id,
    required this.clientData,
    this.attestationObject,
    this.authenticatorData,
    this.signature,
    this.userHandle,
  });

  /// The response [json] holds, or null when it is not the JSON of a
  /// public key credential, or a field is too long or not base64url.
  static PasskeyResponse? read(Map<String, Object?> json) {
    if (json case {
      'rawId': final String rawId,
      'type': 'public-key',
      'response':
          {'clientDataJSON': final String clientData} &&
          final Map<String, Object?> response,
    }) {
      final id = _bytes(rawId, WebAuthn.maxCredentialId);
      final client = _bytes(clientData, WebAuthn.maxClientData);
      if (id == null || id.isEmpty || client == null) return null;
      final optional = [
        for (final (name, limit) in [
          ('attestationObject', WebAuthn.maxAuthenticatorData),
          ('authenticatorData', WebAuthn.maxAuthenticatorData),
          ('signature', 512),
          ('userHandle', 64),
        ])
          switch (response[name]) {
            null => (true, null),
            final String text => switch (_bytes(text, limit)) {
              final bytes? => (true, bytes),
              null => (false, null),
            },
            _ => (false, null),
          },
      ];
      if (optional.any((field) => !field.$1)) return null;
      return PasskeyResponse._(
        id: encodeBase64Url(id),
        clientData: client,
        attestationObject: optional[0].$2,
        authenticatorData: optional[1].$2,
        signature: optional[2].$2,
        userHandle: optional[3].$2,
      );
    }
    return null;
  }

  /// The identifier of the credential, in base64url without padding.
  final String id;

  /// The client data the browser or the platform wrote.
  final Uint8List clientData;

  /// The attestation of a new passkey, or null for a sign-in.
  final Uint8List? attestationObject;

  /// The authenticator data of a sign-in, or null for a new passkey.
  final Uint8List? authenticatorData;

  /// The signature of a sign-in, or null for a new passkey.
  final Uint8List? signature;

  /// The identifier of the user the passkey was made for, or null.
  final Uint8List? userHandle;

  /// The bytes of the base64url [text], or null when it is not base64url
  /// or decodes to more than [limit] bytes.
  static Uint8List? _bytes(String text, int limit) {
    final bare = text.replaceAll('=', '');
    if (bare.length > (limit * 4 + 2) ~/ 3) return null;
    try {
      return decodeBase64Url(bare);
    } on FormatException {
      return null;
    }
  }
}
