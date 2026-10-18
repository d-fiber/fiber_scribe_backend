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

import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/contact/contact.dart';
import 'package:scribe/src/capabilities/security/auth/credential/mfa/second_factor.dart';
import 'package:scribe/src/capabilities/security/auth/credential/passkey/passkey_sign_in.dart';
import 'package:scribe/src/capabilities/security/auth/credential/password/password_sign_in.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/identity_provider.dart';
import 'package:scribe/src/capabilities/security/auth/credential/provider/provider_sign_in.dart';
import 'package:scribe/src/capabilities/security/auth/device/device_proof.dart';
import 'package:scribe/src/capabilities/security/auth/sign_in/code_sign_in.dart';
import 'package:scribe/src/capabilities/security/auth/sign_in/sign_in_result.dart';

/// The ways into an account of one role.
///
/// A project reaches it through [AuthClient.signIn]. Each way answers a
/// [SignInResult]: tokens, a challenge to confirm by code, or a refusal.
///
/// ```dart
/// final device = DeviceProof('device-0001', token: storedDeviceToken);
/// final result = await Auth.user.signIn.password(
///   email: 'ada@example.com',
///   password: 'a long password',
///   device: device,
/// );
/// if (result case ChallengeRequired(:final challenge)) {
///   await Auth.user.signIn.confirm(challenge: challenge, code: '123456', device: device);
/// }
/// ```
final class SignIn {
  /// The ways into accounts of [role].
  SignIn(this.role);

  /// The role these ways open.
  final AuthClient role;

  /// Signs in with [email] and [password], from [device].
  ///
  /// The steps come in this order, each for a reason: the limiter of the
  /// caller; the limiter of the person aimed at, read without counting, so
  /// it refuses once ten failures are spent before any password is tried;
  /// the account of this role that holds the address, an account of
  /// another role never being found; the password, checked even for an
  /// unknown address against a decoy so that both take the same time. Any
  /// failure counts on the limiter of the person aimed at, and a success
  /// costs it nothing. Then the hash is redone when its parameters changed, and
  /// come the ban, the admission of the role, the challenge of a device
  /// not trusted yet, and the session.
  Future<SignInResult> password({
    required String email,
    required String password,
    required DeviceProof device,
  }) => signInWithPassword(role, email, password, device);

  /// Sends a code to [email] that signs in from [device] without a
  /// password, or creates the account with [fields] when no account of the
  /// role holds the address, and answers the challenge to confirm.
  ///
  /// It answers [ChallengeRequired] whether an account holds the address or
  /// not, so a caller learns nothing of who has an account: the owner of an
  /// account gets a sign-in code, a new address gets the code of a sign-up,
  /// and [confirm] spends either. The code proves the address, which counts
  /// as verified from then on, and the device it was sent for, which is
  /// trusted without a second code.
  ///
  /// Ten codes a quarter of an hour from one caller, and five an hour to
  /// one address, are sent at most, after which it answers
  /// [SignInRefusal.tooManyAttempts]. A malformed email, or fields that JSON
  /// cannot keep until the code, answers [SignInRefusal.invalidInput].
  /// Throws a [StateError] when no email can be sent.
  ///
  /// ```dart
  /// final result = await Auth.user.signIn.emailCode(email: 'ada@example.com', device: device);
  /// final challenge = (result as ChallengeRequired).challenge;
  /// await Auth.user.signIn.confirm(challenge: challenge, code: '123456', device: device);
  /// ```
  Future<SignInResult> emailCode({
    required String email,
    required DeviceProof device,
    Map<String, Object?> fields = const {},
  }) => sendCode(role, Contact.email, email, device, fields);

  /// Sends a code by SMS to [phone] that signs in from [device], or creates
  /// the account with [fields] when no account of the role holds the
  /// number, and answers the challenge to confirm, as [emailCode] does by
  /// email.
  ///
  /// The number is read in international form (`+33 6 12 34 56 78` gives
  /// `+33612345678`) and must start with a prefix the role names with
  /// `phonePrefix`; any other answers [SignInRefusal.invalidInput] and
  /// sends nothing. Five codes an hour from one caller, three a quarter of
  /// an hour to one number, and the hourly budget of the role, all numbers
  /// together, are sent at most, after which it answers
  /// [SignInRefusal.tooManyAttempts]. The code proves the phone, which
  /// counts as verified from then on. Throws a [StateError] when no SMS can
  /// be sent.
  ///
  /// ```dart
  /// final result = await Auth.user.signIn.phoneCode(phone: '+33612345678', device: device);
  /// ```
  Future<SignInResult> phoneCode({
    required String phone,
    required DeviceProof device,
    Map<String, Object?> fields = const {},
  }) => sendCode(role, Contact.phone, phone, device, fields);

  /// Confirms the [challenge] with the [code] sent by email or by SMS,
  /// from the same [device] it was sent for: the code of a new device or of
  /// a sign-in without password, which opens a session, or the code of a
  /// sign-up, which creates its account.
  ///
  /// The limiter of the caller counts each confirmation as a sign-in. A
  /// code takes five wrong guesses before it is removed, and a code sent
  /// from another device stays in place for its owner. A code sent to an
  /// address the account no longer holds opens nothing. A sign-up whose
  /// address an account took in the meantime answers
  /// [SignInRefusal.unavailable].
  Future<SignInResult> confirm({
    required String challenge,
    required String code,
    required DeviceProof device,
  }) => confirmCode(role, challenge, code, device);

  /// Gives the second factor [code] for the [challenge] of an [MfaRequired]
  /// or an [MfaEnrollmentRequired], from the same [device], and opens the
  /// session once it is right.
  ///
  /// [code] is the current code of the authenticator app, or, for an
  /// account whose app is confirmed, one of its recovery codes. An
  /// enrollment confirms its new app with its first code, and the session
  /// comes with the recovery codes of the app, shown once
  /// (`SignedIn.recoveryCodes`). A wrong code leaves the challenge in place;
  /// five a quarter of an hour block the second factor of the account.
  ///
  /// ```dart
  /// if (result case MfaRequired(:final challenge)) {
  ///   await Auth.user.signIn.secondFactor(challenge: challenge, code: '123456', device: device);
  /// }
  /// ```
  Future<SignInResult> secondFactor({
    required String challenge,
    required String code,
    required DeviceProof device,
  }) => confirmSecondFactor(role, challenge, code, device);

  /// The options a passkey needs to sign in from [device], with a challenge
  /// of five minutes, or a refusal when the caller tries too often.
  ///
  /// The client hands `PasskeyChallenge.options` to
  /// `navigator.credentials.get` or to the passkey API of its platform,
  /// then sends the answer to [passkey]. No account is named: the platform
  /// offers the passkeys it holds for the domain. Throws a [StateError]
  /// when the project serves no passkey.
  ///
  /// ```dart
  /// final options = await Auth.user.signIn.passkeyOptions(device: device) as PasskeyChallenge;
  /// ```
  Future<SignInResult> passkeyOptions({required DeviceProof device}) =>
      passkeyOptionsOf(role, device);

  /// Signs in with the passkey [credential], the JSON of
  /// `PublicKeyCredential.toJSON()` that answers [passkeyOptions], from the
  /// same [device].
  ///
  /// A passkey verifies its user, with a fingerprint, a face or a PIN, so
  /// it asks for no password and no second factor. Any check that fails,
  /// the origin, the domain, the signature, a counter that went back,
  /// answers [SignInRefusal.invalidCredentials].
  ///
  /// ```dart
  /// final result = await Auth.user.signIn.passkey(credential: body.credential, device: device);
  /// ```
  Future<SignInResult> passkey({
    required Map<String, Object?> credential,
    required DeviceProof device,
  }) => signInWithPasskey(role, credential, device);

  /// A nonce for one sign-in through Google, Apple or an OpenID Connect
  /// provider from [device] ([NonceIssued]), or a refusal when the caller
  /// tries too often.
  ///
  /// The identity token of a provider proves a person to whoever holds it,
  /// and travels through the client, its logs and every proxy on the way;
  /// a nonce the server issues, carried by the token and spent once, makes
  /// a copied token useless. The client asks one right before the
  /// provider's sign-in, gives it to the provider (as is, or its SHA-256 in
  /// hexadecimal for Apple), then sends it here with the token, from the
  /// same device, within ten minutes. The limiter of the caller counts each
  /// call as a sign-in.
  ///
  /// ```dart
  /// final issued = await Auth.user.signIn.nonce(device: device) as NonceIssued;
  /// // hand issued.nonce to Google's sign-in, then:
  /// await Auth.user.signIn.google(idToken, nonce: issued.nonce, device: device);
  /// ```
  Future<SignInResult> nonce({required DeviceProof device}) =>
      providerNonceOf(role, device);

  /// Signs in with the identity token Google gave the client for [nonce],
  /// creating the account with [fields] when the person is new.
  ///
  /// [nonce] is the one [SignIn.nonce] issued to [device], which the client
  /// passed to Google's sign-in and which the token must carry; it is
  /// spent here, so a token copied on its way, with its nonce, opens
  /// nothing.
  ///
  /// ```dart
  /// final result = await Auth.user.signIn.google(idToken, nonce: nonce, device: device);
  /// ```
  Future<SignInResult> google(
    String idToken, {
    required String nonce,
    required DeviceProof device,
    Map<String, Object?> fields = const {},
  }) => signInWithProvider(
    role,
    IdentityProvider.google,
    idToken,
    nonce,
    device,
    fields,
  );

  /// Signs in with the identity token the OpenID Connect provider the role
  /// names [provider] gave the client for [nonce], creating the account
  /// with [fields] when the person is new.
  ///
  /// The client signs the person in at the provider with its own library,
  /// the authorization code and PKCE included, asks the scope `openid`
  /// with [nonce], the one [SignIn.nonce] issued to [device], and sends
  /// the identity token here. The token must be signed RS256 or ES256 by a
  /// key of the provider's discovery document, name its issuer exactly,
  /// be meant for one of its client identifiers, and carry the nonce,
  /// which is spent. A provider the role does not name answers
  /// [SignInRefusal.invalidCredentials], like a token that does not verify;
  /// a provider out of reach, [SignInRefusal.providerUnavailable]. An
  /// account is linked by email only when the token says the provider
  /// proved it (`email_verified`), as for Google.
  ///
  /// ```dart
  /// final result = await Auth.staff.signIn.openId(
  ///   'keycloak',
  ///   body.idToken,
  ///   nonce: body.nonce,
  ///   device: device,
  /// );
  /// ```
  Future<SignInResult> openId(
    String provider,
    String idToken, {
    required String nonce,
    required DeviceProof device,
    Map<String, Object?> fields = const {},
  }) => signInWithProvider(
    role,
    AuthCapability.runtime.openIdProvider(role, provider),
    idToken,
    nonce,
    device,
    fields,
  );

  /// Signs in with the identity token Apple gave the client for [nonce],
  /// creating the account with [fields] when the person is new.
  ///
  /// The client hands Apple's sign-in the SHA-256 in hexadecimal of the
  /// nonce [SignIn.nonce] issued to [device], and sends the nonce itself
  /// here with the token, as [google] says.
  ///
  /// Once the project sets `APPLE_TEAM_ID`, `APPLE_KEY_ID` and
  /// `APPLE_PRIVATE_KEY`, the client also sends the authorization [code]
  /// Apple gave it with the token, which the server trades for a refresh
  /// token within the five minutes the code lives: deleting the account
  /// then revokes the person's authorization at Apple, as the App Store
  /// asks. A sign-in without [code] answers [SignInRefusal.invalidInput].
  /// A sign-in on the web passes the [redirectUri] it gave Apple's sign-in;
  /// an app on a device passes none.
  ///
  /// ```dart
  /// final result = await Auth.user.signIn.apple(
  ///   body.idToken,
  ///   nonce: body.nonce,
  ///   code: body.authorizationCode,
  ///   device: device,
  /// );
  /// ```
  Future<SignInResult> apple(
    String idToken, {
    required String nonce,
    required DeviceProof device,
    String? code,
    String? redirectUri,
    Map<String, Object?> fields = const {},
  }) => signInWithProvider(
    role,
    IdentityProvider.apple,
    idToken,
    nonce,
    device,
    fields,
    code: code,
    redirectUri: redirectUri,
  );
}
