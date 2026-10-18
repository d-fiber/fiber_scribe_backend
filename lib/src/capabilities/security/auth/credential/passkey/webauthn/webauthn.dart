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
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/encoding/cbor.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/encoding/cose_key.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';

/// The checks WebAuthn asks of a relying party, for one site: the client
/// data a browser signs, and the data of the authenticator.
///
/// A passkey resists phishing because the browser writes the origin of the
/// page into what the passkey signs, and the authenticator the hash of the
/// site it was made for: a page that imitates the site gets a signature
/// that names the wrong origin, which the checks here refuse. Every value
/// read from the client is bounded before it is decoded.
///
/// ```dart
/// final webauthn = WebAuthn(rpId: 'example.com', origins: {'https://example.com'});
/// final challenge = webauthn.challengeOf(clientData, 'webauthn.get');
/// final data = webauthn.authenticatorData(authenticatorData);
/// ```
@immutable
final class WebAuthn {
  /// The checks for the relying party [rpId], whose pages are served from
  /// [origins].
  WebAuthn({required this.rpId, required this.origins})
    : _rpIdHash = sha256.convert(utf8.encode(rpId)).bytes;

  /// The most bytes of client data read.
  static const int maxClientData = 4096;

  /// The most bytes of authenticator data or attestation read.
  static const int maxAuthenticatorData = 16384;

  /// The longest credential identifier WebAuthn allows.
  static const int maxCredentialId = 1023;

  /// The domain the passkeys are made for, such as `example.com`.
  final String rpId;

  /// The origins whose pages may use the passkeys, such as
  /// `https://example.com`, or `android:apk-key-hash:...` for an app.
  final Set<String> origins;

  /// The SHA-256 of [rpId], which the authenticator data starts with.
  final List<int> _rpIdHash;

  /// The challenge of [clientData], in base64url, when its `type` is
  /// [type], its origin one of [origins], and it is not sent from another
  /// origin; null otherwise.
  String? challengeOf(List<int> clientData, String type) {
    if (clientData.length > maxClientData) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(clientData));
    } on FormatException {
      return null;
    }
    if (decoded case {
      'type': final String readType,
      'challenge': final String challenge,
      'origin': final String origin,
    } when readType == type && origins.contains(origin)) {
      return decoded['crossOrigin'] == true ? null : challenge;
    }
    return null;
  }

  /// The data of the authenticator [bytes] hold, when they are made for
  /// [rpId] and say that the user was present and verified; null
  /// otherwise.
  ///
  /// The verification of the user, a fingerprint, a face or a PIN, is
  /// required: it is what makes a passkey worth a password and a second
  /// factor at once.
  AuthenticatorData? authenticatorData(List<int> bytes) {
    if (bytes.length < 37 || bytes.length > maxAuthenticatorData) return null;
    final data = Uint8List.fromList(bytes);
    for (var index = 0; index < 32; index++) {
      if (data[index] != _rpIdHash[index]) return null;
    }
    final flags = data[32];
    if (flags & _userPresent == 0 || flags & _userVerified == 0) return null;
    final signCount = ByteData.sublistView(data, 33, 37).getUint32(0);
    if (flags & _attestedData == 0) {
      return AuthenticatorData._(signCount, flags, null, null);
    }
    if (data.length < 55) return null;
    final idLength = ByteData.sublistView(data, 53, 55).getUint16(0);
    final keyStart = 55 + idLength;
    if (idLength == 0 ||
        idLength > maxCredentialId ||
        keyStart >= data.length) {
      return null;
    }
    final int keyEnd;
    try {
      keyEnd = Cbor.decode(data, keyStart).$2;
    } on FormatException {
      return null;
    }
    final key = CoseKey.parse(Uint8List.sublistView(data, keyStart, keyEnd));
    if (key == null) return null;
    return AuthenticatorData._(
      signCount,
      flags,
      encodeBase64Url(Uint8List.sublistView(data, 55, keyStart)),
      (key, Uint8List.sublistView(data, keyStart, keyEnd)),
    );
  }

  /// The authenticator data inside the attestation [attestationObject],
  /// whose statement is not checked, or null when it is not one.
  ///
  /// Registration asks for no attestation: which model of authenticator
  /// made a passkey is not a question this server answers, and checking
  /// the chains of every maker would trust their roots for nothing more.
  Uint8List? attestedData(List<int> attestationObject) {
    if (attestationObject.length > maxAuthenticatorData) return null;
    try {
      return switch (Cbor.decode(attestationObject).$1) {
        {'fmt': String(), 'authData': final Uint8List data} => data,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  /// The flag of a user who touched the authenticator.
  static const int _userPresent = 0x01;

  /// The flag of a user the authenticator verified.
  static const int _userVerified = 0x04;

  /// The flag of a passkey that may be backed up to the cloud of its
  /// maker.
  static const int backupEligible = 0x08;

  /// The flag of a passkey backed up.
  static const int backedUp = 0x10;

  /// The flag of authenticator data that carries a new credential.
  static const int _attestedData = 0x40;
}

/// What an authenticator says in the data it signs.
@immutable
final class AuthenticatorData {
  /// The data of [signCount] and [flags], with the credential and its key
  /// at registration.
  const AuthenticatorData._(
    this.signCount,
    this.flags,
    this.credentialId,
    this._key,
  );

  /// How many times the passkey signed, or zero for a passkey that does
  /// not count, as most synced passkeys do not.
  final int signCount;

  /// The flags of the data, such as [WebAuthn.backedUp].
  final int flags;

  /// The identifier of a new credential, in base64url, or null outside a
  /// registration.
  final String? credentialId;

  /// The public key of a new credential and its COSE bytes, or null.
  final (CoseKey, Uint8List)? _key;

  /// The public key of a new credential, or null.
  CoseKey? get key => _key?.$1;

  /// The COSE bytes of the key of a new credential, in base64url, as they
  /// are stored, or null.
  String? get encodedKey => switch (_key) {
    (_, final bytes) => encodeBase64Url(bytes),
    null => null,
  };

  /// Whether the passkey is backed up to the cloud of its maker.
  bool get isBackedUp => flags & WebAuthn.backedUp != 0;
}
