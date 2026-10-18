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
import 'package:scribe/src/types/errors/refusal.dart';
import 'package:scribe/src/types/scope/system.dart';

/// Who is making the current request, once something has proven it.
///
/// Being an administrator is not a kind of caller: it is a fact about an
/// account, carried by [AuthenticatedCaller.role] and checked where roles and
/// permissions are, never by the access check of a route.
///
/// Proving a caller is the work of an authentication middleware: when the
/// user it finds is a [Caller], such as an [AuthenticatedCaller] returned by
/// the `authenticator` of `bearerAuthentication<AuthenticatedCaller>`, it
/// records it in the `RequestScope` of the request, where the owner filter
/// of the tables and the row-level security of Postgres read it.
///
/// A route asks a caller what it proves with [account], [requireRole] and
/// [requireService], which `RequestContext` and the context double of
/// `package:scribe/testing.dart` both forward to, so a route meets the same
/// rules in a test as on the server.
///
/// ```dart
/// const ana = AuthenticatedCaller(id: 'ana', role: 'admin');
/// ana.account?.id; // ana
/// ana.requireRole('admin').origin; // role:admin
/// Caller.anonymous.requireService(); // throws a Refusal.denied
/// ```
@immutable
sealed class Caller {
  /// A caller, built as one of the four cases.
  const Caller();

  /// A caller that nothing has proven.
  static const Caller anonymous = AnonymousCaller._();

  /// A caller that proved the internal secret.
  static const Caller service = ServiceCaller._();

  /// A caller that a route recognised by its webhook signature.
  static const Caller webhook = WebhookCaller._();

  /// The account behind this caller, or null when it is not one.
  AuthenticatedCaller? get account => null;

  /// The proof that this caller is an account of [role], which reads and
  /// writes past the owner filter of a table, named `role:<role>`.
  ///
  /// Throws a [Refusal.denied], answered `403`, for any other caller.
  ///
  /// ```dart
  /// const AuthenticatedCaller(id: 'ana', role: 'admin')
  ///     .requireRole('admin')
  ///     .origin; // role:admin
  /// ```
  System requireRole(String role) =>
      throw const Refusal.denied('This call is reserved to another role.');

  /// The proof that this caller is another service, which proved the
  /// internal secret, named `service`.
  ///
  /// Throws a [Refusal.denied], answered `403`, for any other caller.
  System requireService() =>
      throw const Refusal.denied('This call is reserved to a service.');
}

/// A caller that nothing has proven.
final class AnonymousCaller extends Caller {
  /// The anonymous caller, only ever [Caller.anonymous].
  const AnonymousCaller._();
}

/// A caller behind a valid session.
final class AuthenticatedCaller extends Caller {
  /// A caller for the account [id], with the [role] its deployment gives it.
  const AuthenticatedCaller({
    required this.id,
    required this.role,
    this.permissions = const {},
    this.sessionId,
    this.expiresAt,
  });

  /// The identifier of the account, a UUID version 7.
  final String id;

  /// The word the deployment gives this account, such as `user` or `admin`.
  final String role;

  /// What the deployment grants this account beyond its role.
  final Set<String> permissions;

  /// The session the call came through, when the proof was a session.
  final String? sessionId;

  /// When the proof of this caller stops being accepted, or `null` when it
  /// does not expire.
  ///
  /// A request ends long before; a connection that stays open, such as a
  /// WebSocket, is closed at this instant unless a fresh proof replaces it.
  final DateTime? expiresAt;

  /// Whether this caller holds every permission in [required].
  bool grants(Iterable<String> required) =>
      required.every(permissions.contains);

  /// This caller itself, the only kind that is an account.
  @override
  AuthenticatedCaller get account => this;

  /// The proof of [role] when it is the [role] of this account, a
  /// [Refusal.denied] otherwise.
  @override
  System requireRole(String role) => role == this.role
      ? System.trusted('role:$role')
      : super.requireRole(role);
}

/// A caller that proved the internal secret, such as another service.
final class ServiceCaller extends Caller {
  /// The service caller, only ever [Caller.service].
  const ServiceCaller._();

  /// The proof of a service, which this caller always gives.
  @override
  System requireService() => const System.trusted('service');
}

/// A caller that a route recognised by its webhook signature.
final class WebhookCaller extends Caller {
  /// The webhook caller, only ever [Caller.webhook].
  const WebhookCaller._();
}
