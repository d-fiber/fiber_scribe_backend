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

import 'package:scribe/src/capabilities/security/auth/account/admission.dart';
import 'package:scribe/src/capabilities/security/auth/account/lifecycle/account_creation.dart';
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/contact/contact.dart';
import 'package:scribe/src/capabilities/security/auth/credential/password/acceptable_password.dart';
import 'package:scribe/src/capabilities/security/auth/device/device_proof.dart';
import 'package:scribe/src/capabilities/security/auth/limits/auth_limits.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/auth_notice.dart';
import 'package:scribe/src/capabilities/security/auth/sign_in/sign_in_result.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The ways to create an account of one role.
///
/// A project reaches it through [AuthClient.signUp].
///
/// ```dart
/// final result = await Auth.user.signUp.password(
///   email: 'ada@example.com',
///   password: 'a long password',
///   device: DeviceProof('device-0001'),
///   fields: {'first_name': 'Ada'},
/// );
/// ```
final class SignUp {
  /// The ways to create accounts of [role].
  SignUp(this.role);

  /// The most bytes the fields of a sign-up that waits for its code take
  /// once written as JSON, since they wait in the database.
  static const int maxPendingFields = 16 * 1024;

  /// The role these ways create.
  final AuthClient role;

  /// Creates an account with [email] and [password], writes the rows of
  /// the project with [fields], trusts [device], and opens a session; or,
  /// in a role that requires a verified email, sends a code first.
  ///
  /// The limiters come first, then the admission of the role, then the
  /// hash of the password, computed outside any transaction to keep it
  /// short.
  ///
  /// By default the account is created at once (`createAccount`), and a
  /// link that proves the email is sent once it exists, when the mail can
  /// send it. An email already in use answers [SignInRefusal.unavailable],
  /// which a sign-up that opens a session cannot hide.
  ///
  /// In a role that calls `requireVerifiedEmail`, it answers
  /// [ChallengeRequired] whether the address is free or not, and creates
  /// nothing yet: a free address receives a code, which `signIn.confirm`
  /// spends to create the account with this password and these [fields];
  /// the owner of a taken address receives the notice
  /// [AuthNoticeKind.accountExists], and the challenge answered names no
  /// code. Fields that JSON cannot write, or that take more than
  /// [maxPendingFields] bytes, answer [SignInRefusal.invalidInput]. Throws a
  /// [StateError] when no email can be sent.
  ///
  /// An email or a password of the wrong form answers
  /// [SignInRefusal.invalidInput], and a password found in a leak, in a
  /// role that refuses them, [SignInRefusal.breachedPassword], whatever
  /// the address.
  Future<SignInResult> password({
    required String email,
    required String password,
    required DeviceProof device,
    Map<String, Object?> fields = const {},
  }) async {
    final normalized = normalizeEmail(email);
    if (normalized == null || !isAcceptablePassword(password)) {
      return const SignInRefused(SignInRefusal.invalidInput);
    }
    if (await AuthLimits.firstLimited([
          (AuthLimits.signUpCaller(role.name), AuthLimits.callerBucket()),
          (
            AuthLimits.signUpTarget(role.name),
            AuthLimits.targetBucket(normalized),
          ),
        ])
        case final Limited limited) {
      return SignInRefused.limited(limited);
    }
    final account = Account(
      id: AccountId(Identifier.next()),
      role: role.name,
      email: normalized,
      createdAt: Clock.now(),
    );
    if (await role.admission(account) case NotAdmitted(:final reason)) {
      return SignInRefused(SignInRefusal.notAdmitted, detail: reason);
    }
    final runtime = AuthCapability.runtime;
    if (await runtime.refusesPassword(role, password)) {
      return const SignInRefused(SignInRefusal.breachedPassword);
    }
    final hash = await runtime.hasher.hash(password);
    if (role.verifiesEmailFirst) {
      return _proveFirst(normalized, hash, device, fields);
    }
    final result = await createAccount(
      role,
      account,
      NewCredential('password', secret: hash),
      device,
      fields,
      'password',
    );
    if (result is SignedIn) {
      await AuthCapability.requestEmailVerification(account.id);
    }
    return result;
  }

  /// Sends the code that proves [email] before an account with the
  /// password [hash] and [fields] is created, or, when an account of the
  /// role holds [email], tells its owner and answers a challenge that
  /// names no code.
  Future<SignInResult> _proveFirst(
    String email,
    String hash,
    DeviceProof device,
    Map<String, Object?> fields,
  ) async {
    final runtime = AuthCapability.runtime;
    if (!runtime.messages.canSend(TokenPurpose.signUp)) {
      throw StateError(
        'The role ${role.name} requires a verified email, but no email can '
        'be sent: open the mail before signing anyone up.',
      );
    }
    final payload = pendingSignUp(hash, fields);
    if (payload == null) return const SignInRefused(SignInRefusal.invalidInput);
    final holder = await Contact.email.holder(role.name, email);
    if (holder != null) {
      await runtime.messages.notify(role, holder, AuthNoticeKind.accountExists);
      return ChallengeRequired(runtime.tokens.decoy());
    }
    final (challenge, code) = await runtime.tokens.code(
      role: role.name,
      purpose: TokenPurpose.signUp,
      target: email,
      deviceKey: device.id,
      payload: payload,
    );
    await runtime.messages.send(
      role,
      TokenPurpose.signUp,
      email: email,
      secret: code,
    );
    return ChallengeRequired(challenge);
  }

  /// The JSON a sign-up waiting for its code keeps until it is confirmed:
  /// the password [hash], when it has one, and the [fields] of the
  /// project; or null when the fields cannot be written or take more than
  /// [maxPendingFields] bytes.
  static String? pendingSignUp(String? hash, Map<String, Object?> fields) {
    if (!_isJson(fields)) return null;
    final written = jsonEncode(fields);
    if (utf8.encode(written).length > maxPendingFields) return null;
    return jsonEncode({'password': ?hash, 'fields': fields});
  }

  /// Whether JSON writes [value] as it is: null, a boolean, a finite
  /// number, a text, or a list or a map of text keys made of those.
  static bool _isJson(Object? value) => switch (value) {
    null || bool() || String() => true,
    final num number => number.isFinite,
    final List<Object?> list => list.every(_isJson),
    final Map<String, Object?> map => map.values.every(_isJson),
    _ => false,
  };
}
