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

import 'package:scribe/src/http/rate_limit/rate_decision.dart';

/// What a change asked by the owner of an account ended as: done, a code to
/// confirm, an authenticator app to confirm, recovery codes to keep, or
/// refused.
///
/// A sensitive change, a new email, a new phone, a deleted account, answers
/// the same three ways, so a route turns each into a response the same way.
///
/// ```dart
/// return switch (await Auth.user.account.requestEmailChange(caller, email)) {
///   CodeSent(:final challenge) => Ok({'challenge': challenge}, status: 202),
///   Changed() => Ok(const {}),
///   ChangeRefused(:final reason) => Failure(Refusal.denied(reason.name)),
/// };
/// ```
sealed class AccountChange {
  /// A result, built by one of the subclasses.
  const AccountChange();
}

/// The change is done.
final class Changed extends AccountChange {
  /// A change done.
  const Changed();
}

/// A code went to the new address, or to the owner, and the change waits
/// for it.
final class CodeSent extends AccountChange {
  /// A change that waits for the code of [challenge].
  const CodeSent(this.challenge);

  /// The identifier to send back with the code.
  final String challenge;
}

/// An authenticator app was started: its owner adds [secret] to it, then
/// confirms a first code.
final class TotpStarted extends AccountChange {
  /// An app of [secret], whose QR code carries [uri].
  const TotpStarted({required this.secret, required this.uri});

  /// The secret of the app, in base32, for a person who types it.
  final String secret;

  /// The `otpauth://` address a QR code carries.
  final Uri uri;
}

/// The options a new passkey needs, which the client hands to
/// `navigator.credentials.create` or to the passkey API of its platform.
final class PasskeyCreation extends AccountChange {
  /// The creation of [options].
  const PasskeyCreation(this.options);

  /// The `publicKey` options of WebAuthn, in their JSON form.
  final Map<String, Object?> options;
}

/// A new set of recovery codes, shown to their owner once and never again.
final class RecoveryCodesIssued extends AccountChange {
  /// The set [codes].
  const RecoveryCodesIssued(this.codes);

  /// The codes, each spent once, written `ABCDE-FGHIJ`.
  final List<String> codes;
}

/// The change is refused.
final class ChangeRefused extends AccountChange {
  /// A refusal for [reason], with [retryAfter] when trying again later may
  /// work.
  const ChangeRefused(this.reason, {this.retryAfter})
    : limiterUnavailable = false;

  /// The refusal of a limit that refused the call with [decision], a
  /// [ChangeRefusal.tooManyAttempts] that keeps its wait and whether the
  /// limit could count at all.
  ChangeRefused.limited(Limited decision)
    : reason = ChangeRefusal.tooManyAttempts,
      retryAfter = decision.retryAfter,
      limiterUnavailable = decision.unavailable;

  /// Why the change is refused.
  final ChangeRefusal reason;

  /// How long to wait before trying again, for
  /// [ChangeRefusal.tooManyAttempts].
  final Duration? retryAfter;

  /// Whether a limit refused the call because it could not count it,
  /// Valkey being out, rather than because the caller is over it.
  ///
  /// The limits fail closed, so the change is refused with
  /// [ChangeRefusal.tooManyAttempts] all the same; a route answers it 503
  /// with the `Retry-After` of [retryAfter] rather than 429.
  final bool limiterUnavailable;
}

/// Why a change is refused.
enum ChangeRefusal {
  /// The owner did not prove who they are on this session in the last ten
  /// minutes: the client asks for the password or a code, through
  /// `reauthenticate`, then tries again.
  reauthenticationRequired,

  /// The caller is not a session of an account of this role, or the
  /// password or the code is wrong.
  invalidCredentials,

  /// The new address has not the form of one, is the current one, or is a
  /// phone outside the prefixes of the role; for a move to another role,
  /// the account does not exist or is already in that role.
  invalidInput,

  /// An account of the role already holds the new address; for a move to
  /// another role, an account of that role already holds the email, the
  /// phone or the identity at a provider of the account moved.
  unavailable,

  /// The new password appears in a leak of another service, and the role
  /// refuses those (`rejectBreachedPasswords`).
  breachedPassword,

  /// Too many attempts for this account or from this caller.
  tooManyAttempts,
}
