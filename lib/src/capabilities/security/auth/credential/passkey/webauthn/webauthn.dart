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

import 'package:engine/kit.dart'
    show RelyingParty, WebAuthnData, webAuthnAttestedData;
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/encoding/cose_key.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';

/// The checks WebAuthn asks of a relying party, for one site: the client
/// data a browser signs, and the data of the authenticator.
///
/// A passkey resists phishing because the browser writes the origin of the
/// page into what the passkey signs, and the authenticator the hash of the
/// site it was made for: a page that imitates the site gets a signature
/// that names the wrong origin, which the checks here refuse. The kit of
/// the engine reads every value, bounded before it is decoded, so that a
/// passkey registered by a server in one language signs in on a server in
/// another.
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
    : _party = RelyingParty(rpId, origins: origins);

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

  /// The checks of [rpId] and [origins], kept by the kit.
  final RelyingParty _party;

  /// The challenge of [clientData], in base64url, when its `type` is
  /// [type], its origin one of [origins], and it is not sent from another
  /// origin; null otherwise.
  String? challengeOf(List<int> clientData, String type) =>
      _party.challengeOf(clientData, type);

  /// The data of the authenticator [bytes] hold, when they are made for
  /// [rpId] and say that the user was present and verified; null
  /// otherwise.
  ///
  /// The verification of the user, a fingerprint, a face or a PIN, is
  /// required: it is what makes a passkey worth a password and a second
  /// factor at once. Data that carries a new credential is refused unless
  /// its identifier is 1 to [maxCredentialId] bytes and its key an ES256 or
  /// RS256 key [CoseKey.parse] reads.
  AuthenticatorData? authenticatorData(List<int> bytes) =>
      switch (_party.authenticatorData(bytes)) {
        null => null,
        final data => AuthenticatorData._(
          data,
          switch (data.key) {
            final key? => CoseKey.parse(key),
            null => null,
          },
        ),
      };

  /// The authenticator data inside the attestation [attestationObject],
  /// whose statement is not checked, or null when it is not one.
  ///
  /// Registration asks for no attestation: which model of authenticator
  /// made a passkey is not a question this server answers, and checking
  /// the chains of every maker would trust their roots for nothing more.
  Uint8List? attestedData(List<int> attestationObject) =>
      webAuthnAttestedData(attestationObject);

  /// The flag of a passkey that may be backed up to the cloud of its
  /// maker.
  static const int backupEligible = 0x08;

  /// The flag of a passkey backed up.
  static const int backedUp = 0x10;
}

/// What an authenticator says in the data it signs.
@immutable
final class AuthenticatorData {
  /// The data the kit read in [_data], with the key of a new credential
  /// [key].
  const AuthenticatorData._(this._data, this.key);

  /// The data as the kit read it.
  final WebAuthnData _data;

  /// The public key of a new credential, or null.
  final CoseKey? key;

  /// How many times the passkey signed, or zero for a passkey that does
  /// not count, as most synced passkeys do not.
  int get signCount => _data.signCount;

  /// The flags of the data, such as [WebAuthn.backedUp].
  int get flags => _data.flags;

  /// The identifier of a new credential, in base64url, or null outside a
  /// registration.
  String? get credentialId => switch (_data.credentialId) {
    final id? => encodeBase64Url(id),
    null => null,
  };

  /// The COSE bytes of the key of a new credential, in base64url, as they
  /// are stored, or null.
  String? get encodedKey => switch (_data.key) {
    final bytes? => encodeBase64Url(bytes),
    null => null,
  };

  /// Whether the passkey is backed up to the cloud of its maker.
  bool get isBackedUp => flags & WebAuthn.backedUp != 0;
}
