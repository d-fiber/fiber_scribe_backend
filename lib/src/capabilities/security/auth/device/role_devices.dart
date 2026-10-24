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
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The devices of the accounts of one role.
///
/// Every call checks that the account is of this role: the devices of all
/// roles share one table, and without that check a route of one role could
/// list and remove the devices of any account.
///
/// ```dart
/// final devices = await Auth.user.devices.of(AccountId(caller.id));
/// await Auth.user.devices.remove(AccountId(caller.id), devices.last.id);
/// ```
final class RoleDevices {
  /// The devices of accounts of [role].
  RoleDevices(this.role);

  /// The role whose devices these are.
  final AuthClient role;

  /// The devices of [accountId], the most recently seen first; none when
  /// the account is not of this role.
  Future<List<Device>> of(AccountId accountId) async => await _ofRole(accountId)
      ? AuthCapability.runtime.devices.of(accountId)
      : const [];

  /// Removes the device [deviceId] of [accountId] and closes the sessions
  /// of [accountId] opened on it, and answers whether it existed.
  ///
  /// A device of another account is left as it is, with its sessions, so a
  /// route that passes the identifier its caller sent cannot sign anyone
  /// else out; an identifier that is not one scribe writes answers false.
  Future<bool> remove(AccountId accountId, DeviceId deviceId) async {
    if (!Identifier.isValid(deviceId) || !await _ofRole(accountId)) {
      return false;
    }
    final runtime = AuthCapability.runtime;
    await runtime.sessions.revokeDevice(accountId, deviceId);
    return runtime.devices.remove(accountId, deviceId);
  }

  /// Whether [accountId] names an account of this role.
  ///
  /// An [accountId] that is not an identifier scribe writes, such as a path
  /// segment a route passes as it came, names none, without a query.
  Future<bool> _ofRole(AccountId accountId) async =>
      Identifier.isValid(accountId) &&
      (await accountTable.find(accountId))?.role == role.name;
}
