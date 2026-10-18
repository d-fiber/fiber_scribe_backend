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

import 'package:meta/meta.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// What happened to an account, as the callbacks of `AuthCapability` hear
/// it: who, of which role, and how, never a secret nor an address.
///
/// A project reacts to its accounts, a welcome email when one is created or
/// an alert when one is banned, without touching the flows of `auth`: it
/// gives a callback to `AuthCapability.onAccountCreated`, `onSignedIn`,
/// `onPasswordChanged`, `onBanned`, `onContactChanged`,
/// `onAccountDeleted` or `onRoleChanged`, which receives this event. It is a
/// `JsonModel`, registered with `Models` by `AuthCapability.open`, so a
/// callback whose work must survive a restart or be retried pushes it as
/// is to a queue of the project.
///
/// ```dart
/// AuthCapability.onAccountCreated(
///   (event) => Queue.welcomeEmails.push(WelcomeEmail(accountId: event.accountId)),
/// );
/// ```
@immutable
final class AccountEvent implements JsonModel {
  /// An event about [accountId] of [role], by [method].
  const AccountEvent({
    required this.accountId,
    required this.role,
    required this.method,
    this.previousRole,
  });

  /// The event written in [json], as [toJson] writes it.
  factory AccountEvent.fromJson(Map<String, Object?> json) => AccountEvent(
    accountId: json['account_id']! as String,
    role: json['role']! as String,
    method: json['method']! as String,
    previousRole: json['previous_role'] as String?,
  );

  /// The identifier of the account.
  final String accountId;

  /// The name of the role of the account.
  final String role;

  /// How it happened: `password`, `email` (a code sent to the address),
  /// `phone` (a code sent by SMS), `google`, `apple`, `openid:` and the
  /// name of an OpenID Connect provider (`openid:keycloak`), `passkey`,
  /// `reset`, `ban`, `delete` or `role` (an account moved to another
  /// role).
  final String method;

  /// The role the account left, for a move to another role (method
  /// `role`), or null for every other event.
  final String? previousRole;

  @override
  Map<String, Object?> toJson() => {
    'account_id': accountId,
    'role': role,
    'method': method,
    'previous_role': ?previousRole,
  };
}
