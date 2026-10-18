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

import 'package:scribe/src/capabilities/security/auth/session/token/session_tokens.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';

/// What a sign-in, a sign-up or a confirmation ended as.
sealed class SignInResult {
  /// A result, built by one of the subclasses.
  const SignInResult();
}

/// A session is open.
final class SignedIn extends SignInResult {
  /// A sign-in that opened [session], for an account [created] by it or
  /// not, with the [recoveryCodes] of an authenticator app it just
  /// confirmed.
  const SignedIn(this.session, {this.created = false, this.recoveryCodes});

  /// The tokens of the session.
  final SessionTokens session;

  /// Whether this call created the account.
  final bool created;

  /// The recovery codes of the authenticator app this sign-in confirmed,
  /// shown to their owner once and never again, or null.
  final List<String>? recoveryCodes;
}

/// The options a passkey needs to sign in, which the client hands to
/// `navigator.credentials.get` or to the passkey API of its platform.
final class PasskeyChallenge extends SignInResult {
  /// The challenge of [options].
  const PasskeyChallenge(this.options);

  /// The `publicKey` options of WebAuthn, in their JSON form: the
  /// challenge, the domain, the timeout and the verification of the user,
  /// with no credential listed, so the platform offers every passkey it
  /// holds for the domain.
  final Map<String, Object?> options;
}

/// The nonce a device hands the provider before a sign-in through Google,
/// Apple or an OpenID Connect provider, which `signIn.nonce` answers.
final class NonceIssued extends SignInResult {
  /// The nonce [nonce].
  const NonceIssued(this.nonce);

  /// The nonce, 43 characters of base64url, spent by one sign-in from the
  /// same device within ten minutes.
  ///
  /// The client gives it as is to Google or to an OpenID Connect provider,
  /// its SHA-256 in hexadecimal to Apple, and sends it as is to the server
  /// with the identity token.
  final String nonce;
}

/// The first factor passed, and the account asks for the code of its
/// authenticator app, or one of its recovery codes, before a session
/// opens.
final class MfaRequired extends SignInResult {
  /// A sign-in that waits for the second factor of [challenge].
  const MfaRequired(this.challenge);

  /// The ticket to send back with the code, through `signIn.secondFactor`,
  /// within five minutes, from the same device.
  final String challenge;
}

/// The first factor passed, in a role that requires a second factor, for
/// an account that has none: its owner adds [secret] to an authenticator
/// app, then sends a first code before a session opens.
final class MfaEnrollmentRequired extends SignInResult {
  /// A sign-in that waits for the first code of the app of [secret].
  const MfaEnrollmentRequired(
    this.challenge, {
    required this.secret,
    required this.uri,
  });

  /// The ticket to send back with the first code, through
  /// `signIn.secondFactor`, within ten minutes, from the same device.
  final String challenge;

  /// The secret of the app, in base32, for a person who types it.
  final String secret;

  /// The `otpauth://` address a QR code carries, for an app that reads it.
  final Uri uri;
}

/// The identity is proven, but the device must confirm the code sent to
/// the owner of the account.
final class ChallengeRequired extends SignInResult {
  /// A challenge named [challenge].
  const ChallengeRequired(this.challenge);

  /// The identifier to send back with the code.
  final String challenge;
}

/// No session opens.
///
/// A route answers it with the status of its [reason], and a refusal of a
/// limit with the `Retry-After` of [retryAfter]: 429 for a caller over its
/// limit, 503 when [limiterUnavailable] says the limit could not count.
///
/// ```dart
/// SignInRefused(:final reason, :final retryAfter, :final limiterUnavailable)
///     when reason == SignInRefusal.tooManyAttempts =>
///   Failure(limiterUnavailable
///       ? Refusal.unavailable('Try again later.', retryAfter: retryAfter)
///       : Refusal.tooManyRequests('Too many attempts.', retryAfter: retryAfter)),
/// ```
final class SignInRefused extends SignInResult {
  /// A refusal for [reason], with [retryAfter] when trying again later may
  /// work, and [detail] when the ban or the role gave a word.
  const SignInRefused(this.reason, {this.retryAfter, this.detail})
    : limiterUnavailable = false;

  /// The refusal of a limit that refused the call with [decision], a
  /// [SignInRefusal.tooManyAttempts] that keeps its wait and whether the
  /// limit could count at all.
  SignInRefused.limited(Limited decision)
    : reason = SignInRefusal.tooManyAttempts,
      retryAfter = decision.retryAfter,
      limiterUnavailable = decision.unavailable,
      detail = null;

  /// Why no session opens.
  final SignInRefusal reason;

  /// How long to wait before trying again, for [SignInRefusal.tooManyAttempts].
  final Duration? retryAfter;

  /// The ban reason or the word of the role, for [SignInRefusal.banned] and
  /// [SignInRefusal.notAdmitted].
  final String? detail;

  /// Whether a limit refused the call because it could not count it,
  /// Valkey being out, rather than because the caller is over it.
  ///
  /// The limits of sign-in fail closed: while they cannot count, every
  /// attempt is refused with [SignInRefusal.tooManyAttempts], so that an
  /// outage never lets a guesser through. The caller did nothing wrong,
  /// and a route answers it 503 rather than 429.
  final bool limiterUnavailable;
}

/// Why no session opens.
enum SignInRefusal {
  /// The address and the secret do not open an account of this role. The
  /// same answer whether the address exists or not.
  invalidCredentials,

  /// Too many attempts from this caller or against this account.
  tooManyAttempts,

  /// The account is banned.
  banned,

  /// The role does not admit the account.
  notAdmitted,

  /// The sign-up cannot use this address; it reveals that an account holds
  /// it, which a sign-up that opens a session cannot avoid, and which its
  /// limiter keeps slow.
  unavailable,

  /// The email or the password does not have the expected form, or the
  /// call lacks what it needs, such as the authorization code of a sign-in
  /// with Apple once the project set a key of Sign in with Apple.
  invalidInput,

  /// The password appears in a leak of another service, and the role
  /// refuses those (`rejectBreachedPasswords`).
  breachedPassword,

  /// Google or Apple did not answer when its keys were fetched, so the
  /// identity token could not be checked; trying again later may work.
  providerUnavailable,
}
