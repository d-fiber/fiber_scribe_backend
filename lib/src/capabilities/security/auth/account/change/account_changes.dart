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

import 'package:scribe/src/capabilities/security/auth/account/caller_account.dart';
import 'package:scribe/src/capabilities/security/auth/account/change/account_change.dart';
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/contact/contact.dart';
import 'package:scribe/src/capabilities/security/auth/limits/auth_limits.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/auth_notice.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/types/scope/caller.dart';
import 'package:scribe/src/types/values/clock.dart';

/// What the owner of an account of one role changes about it: its email,
/// its phone, or its existence.
///
/// Each change is asked on a session whose owner proved who they are in
/// the last ten minutes (`Auth.user.reauthenticate`); otherwise it answers
/// `ChangeRefusal.reauthenticationRequired`. A new email or phone is proven
/// by a code sent to it, for this session only, before it replaces the old
/// one, so nobody moves an account to an address they do not hold. Once a
/// change is done, the other sessions of the account close, the old email
/// hears of it, and `AuthCapability.onContactChanged` or
/// `onAccountDeleted` is told.
///
/// ```dart
/// final caller = context.caller.account!;
/// final sent = await Auth.user.account.requestEmailChange(caller, 'ada@new.example') as CodeSent;
/// await Auth.user.account.confirmEmailChange(caller, sent.challenge, '123456');
/// await Auth.user.account.delete(caller);
/// ```
final class AccountChanges {
  /// The changes of accounts of [role].
  AccountChanges(this.role);

  /// The role whose accounts these are.
  final AuthClient role;

  /// Sends a code to [email] that proves it before it replaces the email
  /// of the account of [caller].
  ///
  /// It answers [CodeSent], or refuses: [ChangeRefusal.invalidInput] for a
  /// malformed address or the current one, [ChangeRefusal.unavailable] for
  /// an address another account of the role holds, and
  /// [ChangeRefusal.tooManyAttempts] past three changes an hour. Throws a
  /// [StateError] when no email can be sent.
  Future<AccountChange> requestEmailChange(
    AuthenticatedCaller caller,
    String email,
  ) => _request(caller, email, Contact.email);

  /// Replaces the email of the account of [caller] with the address the
  /// code of [challenge] proved, as [code] confirms.
  ///
  /// The address counts as verified, the other sessions of the account
  /// close, the old address receives the notice
  /// [AuthNoticeKind.emailChanged], and the pending codes and links sent to
  /// it stop working, since they prove an address the account no longer
  /// holds.
  Future<AccountChange> confirmEmailChange(
    AuthenticatedCaller caller,
    String challenge,
    String code,
  ) => _confirm(caller, challenge, code, Contact.email);

  /// Sends a code by SMS to [phone] that proves it before it replaces the
  /// phone of the account of [caller], or gives the account its first one.
  ///
  /// It refuses as [requestEmailChange] does, and also a number outside
  /// the prefixes of the role; the SMS counts on the limits of its number
  /// and on the hourly budget of the role. Throws a [StateError] when no
  /// SMS can be sent.
  Future<AccountChange> requestPhoneChange(
    AuthenticatedCaller caller,
    String phone,
  ) => _request(caller, phone, Contact.phone);

  /// Replaces the phone of the account of [caller] with the number the
  /// code of [challenge] proved, as [code] confirms.
  ///
  /// The number counts as verified, the other sessions of the account
  /// close, and the email of the account, when it has one, receives the
  /// notice [AuthNoticeKind.phoneChanged].
  Future<AccountChange> confirmPhoneChange(
    AuthenticatedCaller caller,
    String challenge,
    String code,
  ) => _confirm(caller, challenge, code, Contact.phone);

  /// Deletes the account of [caller], with its credentials, devices,
  /// sessions, bans and pending tokens, and tells
  /// `AuthCapability.onAccountDeleted`.
  ///
  /// The rows the project keeps for the account are the project's to
  /// remove, from that callback.
  Future<AccountChange> delete(AuthenticatedCaller caller) async {
    final found = await callerAccount(role, caller);
    if (found == null) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    final (account, session) = found;
    if (!await AuthCapability.runtime.sessions.isRecent(session, account.id)) {
      return const ChangeRefused(ChangeRefusal.reauthenticationRequired);
    }
    await AuthCapability.deleteAccount(account.id);
    return const Changed();
  }

  /// Sends the code that proves [raw], an address of [contact], for the
  /// account of [caller], once the session is recent, the address is new
  /// to the account and free in the role.
  ///
  /// The change counts on the limit of the account, three an hour, and the
  /// code on the limits of the address it goes to, the hourly budget of
  /// the SMS of the role included.
  Future<AccountChange> _request(
    AuthenticatedCaller caller,
    String raw,
    Contact contact,
  ) async {
    final found = await callerAccount(role, caller);
    if (found == null) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    final (account, session) = found;
    final runtime = AuthCapability.runtime;
    if (!await runtime.sessions.isRecent(session, account.id)) {
      return const ChangeRefused(ChangeRefusal.reauthenticationRequired);
    }
    final address = contact.normalize(role, raw);
    if (address == null || address == contact.addressOf(account)) {
      return const ChangeRefused(ChangeRefusal.invalidInput);
    }
    final limits = [
      (
        AuthLimits.contactChange(role.name),
        AuthLimits.accountBucket(account.id),
      ),
      ...contact.limitsOf(role, address),
    ];
    if (await AuthLimits.firstLimited(limits) case final Limited limited) {
      return ChangeRefused.limited(limited);
    }
    if (await contact.holder(role.name, address) != null) {
      return const ChangeRefused(ChangeRefusal.unavailable);
    }
    final (challenge, code) = await runtime.tokens.code(
      role: role.name,
      purpose: contact.changePurpose,
      target: address,
      deviceKey: session,
      accountId: account.id,
    );
    await contact.deliver(
      runtime.messages,
      role,
      contact.changePurpose,
      address: address,
      secret: code,
      accountId: account.id,
    );
    return CodeSent(challenge);
  }

  /// Spends the code of [challenge] that proves a new address of [contact]
  /// for the session of [caller], writes it, and tells whom it concerns.
  Future<AccountChange> _confirm(
    AuthenticatedCaller caller,
    String challenge,
    String code,
    Contact contact,
  ) async {
    final found = await callerAccount(role, caller);
    if (found == null) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    final (account, session) = found;
    if (await AuthLimits.firstLimited([
          (AuthLimits.signInCaller(role.name), AuthLimits.callerBucket()),
        ])
        case final Limited limited) {
      return ChangeRefused.limited(limited);
    }
    final runtime = AuthCapability.runtime;
    final token = await runtime.tokens.spendCode(
      PendingTokenId(challenge),
      code,
      role: role.name,
      purposes: {contact.changePurpose},
      deviceKey: session,
    );
    if (token == null || token.accountId != account.id) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    final written = await contact.replace(
      account.id,
      token.target,
      Clock.now(),
    );
    if (written is Rejected) {
      return const ChangeRefused(ChangeRefusal.unavailable);
    }
    await runtime.sessions.revokeAll(account.id, keep: session);
    await runtime.tokens.revoke(account.id, contact.outdatedByChange);
    await runtime.messages.notify(role, account, contact.changeNotice);
    final callbacks = AuthCapability.callbacks;
    await callbacks.tell(
      callbacks.contactChanged,
      account.id,
      role.name,
      contact.name,
    );
    return const Changed();
  }
}
