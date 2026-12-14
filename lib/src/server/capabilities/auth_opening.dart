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
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/auth_settings.dart';
import 'package:scribe/src/server/capabilities/capability.dart';

/// `auth`, which opens when the project declares a role and brings its
/// sweep, a cron.
///
/// It opens after the mail, so that `AuthSettings.from` sees `MAIL_URL`
/// and asks for `PUBLIC_URL`, and before the `init` of the project, which
/// may give the callbacks of `AuthCapability`. Without a role, none of its
/// variables is read.
///
/// ```dart
/// await AuthOpening(roles: server.roles).open(opening);
/// ```
@internal
final class AuthOpening implements Capability {
  /// The opening of `auth` for the [roles] of the project.
  const AuthOpening({this.roles = const []});

  /// The roles of the accounts of the project, none when it declares none.
  final List<AuthClient> roles;

  @override
  String get name => 'auth';

  @override
  Future<bool> open(CapabilityOpening opening) async {
    if (roles.isEmpty) return false;
    AuthCapability.open(
      AuthSettings.from(opening.environment),
      roles: roles,
    );
    opening.addCron(AuthCapability.sweep);
    return true;
  }

  @override
  void start() {}

  @override
  Future<void> close() async => AuthCapability.close();
}
