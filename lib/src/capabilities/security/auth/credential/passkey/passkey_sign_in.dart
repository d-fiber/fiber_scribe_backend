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
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/encoding/cose_key.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/webauthn/passkey_response.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:scribe/src/capabilities/security/auth/device/device_proof.dart';
import 'package:scribe/src/capabilities/security/auth/limits/auth_limits.dart';
import 'package:scribe/src/capabilities/security/auth/session/session_opening.dart';
import 'package:scribe/src/capabilities/security/auth/sign_in/sign_in_result.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The journal of `auth`, which names a passkey whose counter went back.
const Logger _log = Logger('auth');

/// The options a passkey of [role] needs to sign in from [device]
/// ([PasskeyChallenge]), with a challenge of five minutes held by the
/// device.
///
/// No credential is listed: the platform offers every passkey it holds for
/// the domain, so the person picks an account without typing an address,
/// and the server learns nothing of who holds one before the signature.
/// The limiter of the caller counts each call as a sign-in. Throws a
/// [StateError] when the project serves no passkey.
Future<SignInResult> passkeyOptionsOf(
  AuthClient role,
  DeviceProof device,
) async {
  if (await AuthLimits.firstLimited([
        (AuthLimits.signInCaller(role.name), AuthLimits.callerBucket()),
      ])
      case final Limited limited) {
    return SignInRefused.limited(limited);
  }
  final runtime = AuthCapability.runtime;
  final webauthn = runtime.webauthn;
  final challenge = await runtime.tokens.challenge(
    role: role.name,
    purpose: TokenPurpose.passkeySignIn,
    deviceKey: device.id,
  );
  return PasskeyChallenge({
    'challenge': challenge,
    'rpId': webauthn.rpId,
    'timeout': TokenPurpose.passkeySignIn.lifetime.inMilliseconds,
    'userVerification': 'required',
    'allowCredentials': const <Object?>[],
  });
}

/// Signs in to [role] with the passkey [credential], the JSON of
/// `PublicKeyCredential.toJSON()` answering [passkeyOptionsOf], from
/// [device].
///
/// The client data must be a sign-in for this device's challenge and an
/// origin of the project; the authenticator data must be made for the
/// domain, with the user present and verified; the signature must be the
/// passkey's, over the authenticator data and the hash of the client data;
/// and a passkey that counts must count past its last use, or a copy of it
/// is at work and the sign-in is refused and logged. Any failure answers
/// [SignInRefusal.invalidCredentials]. The challenge is spent first, so it
/// signs one sign-in at most. Then come the ban and the condition of the
/// role, and the session, with no second factor asked, since the passkey
/// verified its user; an unknown device is trusted, and its owner gets the
/// notice of a new device.
Future<SignInResult> signInWithPasskey(
  AuthClient role,
  Map<String, Object?> credential,
  DeviceProof device,
) async {
  if (await AuthLimits.firstLimited([
        (AuthLimits.signInCaller(role.name), AuthLimits.callerBucket()),
      ])
      case final Limited limited) {
    return SignInRefused.limited(limited);
  }
  final runtime = AuthCapability.runtime;
  final webauthn = runtime.webauthn;
  final response = PasskeyResponse.read(credential);
  final challenge = response == null
      ? null
      : webauthn.challengeOf(response.clientData, 'webauthn.get');
  final token = challenge == null
      ? null
      : await runtime.tokens.spendChallenge(
          challenge,
          role: role.name,
          purpose: TokenPurpose.passkeySignIn,
          deviceKey: device.id,
        );
  final passkey = token == null
      ? null
      : await runtime.passkeys.byCredential(response!.id);
  final account = passkey == null
      ? null
      : await accountTable.find(passkey.accountId);
  final authenticatorData = response?.authenticatorData;
  final signature = response?.signature;
  if (account == null ||
      account.role != role.name ||
      authenticatorData == null ||
      signature == null ||
      !_sameUser(response!.userHandle, account.id)) {
    return const SignInRefused(SignInRefusal.invalidCredentials);
  }
  final data = webauthn.authenticatorData(authenticatorData);
  final key = CoseKey.parse(decodeBase64Url(passkey!.publicKey));
  final signed = [
    ...authenticatorData,
    ...sha256.convert(response.clientData).bytes,
  ];
  if (data == null || key == null || !key.verifies(signed, signature)) {
    return const SignInRefused(SignInRefusal.invalidCredentials);
  }
  if (!await runtime.passkeys.used(passkey, signCount: data.signCount)) {
    _log.warning(
      'passkey counter went back, a copy may be in use',
      fields: {'account': account.id, 'passkey': passkey.id},
    );
    return const SignInRefused(SignInRefusal.invalidCredentials);
  }
  if (await refusalOf(role, account) case final refused?) return refused;
  return completeSession(
    role,
    account,
    device,
    check: DeviceCheck.notice,
    method: 'passkey',
  );
}

/// Whether [userHandle], when the passkey sent one, names [accountId].
bool _sameUser(List<int>? userHandle, AccountId accountId) =>
    userHandle == null ||
    utf8.decode(userHandle, allowMalformed: true) == accountId;
