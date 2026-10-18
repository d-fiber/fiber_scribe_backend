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

import 'package:scribe/src/capabilities/security/auth/account/account_event.dart';
import 'package:scribe/src/capabilities/shared/callbacks.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of `auth`, whose lines carry the scope `auth`.
const Logger _log = Logger('auth');

/// The callbacks a project gives to hear what happened to its accounts:
/// [created], [signedIn], [passwordChanged], [banned], [contactChanged],
/// [deleted] and [roleChanged].
///
/// A flow that already opened its session must not fail because a
/// reaction of the project did: each callback runs after the work it
/// reports, in the process that did it, and one that throws is logged as
/// `callback failed`, with the account, while the person stays signed in.
///
/// `AuthCapability` holds one, adds to it through `onAccountCreated`,
/// `onSignedIn`, `onPasswordChanged` and `onBanned`, and the flows tell it
/// once their work is written.
///
/// ```dart
/// final callbacks = AccountCallbacks();
/// callbacks.banned.add((event) async => alerts.send('${event.accountId} banned'));
/// await callbacks.tell(callbacks.banned, accountId, 'user', 'ban');
/// ```
final class AccountCallbacks {
  /// The callbacks told when a sign-up, with a password or through Google
  /// or Apple, created an account; the session that comes with it is not
  /// also told to [signedIn].
  final Callbacks<AccountEvent> created = Callbacks('created', _log);

  /// The callbacks told when a session opened for an existing account.
  final Callbacks<AccountEvent> signedIn = Callbacks('signedIn', _log);

  /// The callbacks told when a password was replaced, by a reset link or by
  /// its owner.
  final Callbacks<AccountEvent> passwordChanged = Callbacks(
    'passwordChanged',
    _log,
  );

  /// The callbacks told when an account was banned and its sessions closed.
  final Callbacks<AccountEvent> banned = Callbacks('banned', _log);

  /// The callbacks told when the email or the phone of an account was
  /// replaced by its owner.
  final Callbacks<AccountEvent> contactChanged = Callbacks(
    'contactChanged',
    _log,
  );

  /// The callbacks told when an account was deleted, with everything that
  /// hangs on it.
  final Callbacks<AccountEvent> deleted = Callbacks('deleted', _log);

  /// The callbacks told when an account was moved to another role, its
  /// sessions closed.
  final Callbacks<AccountEvent> roleChanged = Callbacks('roleChanged', _log);

  /// Tells [callbacks] that [accountId] of [role] went through [method],
  /// coming from [previousRole] for a move to another role, building the
  /// event only when one listens.
  Future<void> tell(
    Callbacks<AccountEvent> callbacks,
    String accountId,
    String role,
    String method, {
    String? previousRole,
  }) => callbacks.tell(
    () => AccountEvent(
      accountId: accountId,
      role: role,
      method: method,
      previousRole: previousRole,
    ),
    {'account': accountId},
  );

  /// Forgets every callback, for the reset of tests.
  void clear() {
    for (final callbacks in [
      created,
      signedIn,
      passwordChanged,
      banned,
      contactChanged,
      deleted,
      roleChanged,
    ]) {
      callbacks.clear();
    }
  }
}
