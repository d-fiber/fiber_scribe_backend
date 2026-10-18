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

import 'dart:math';

import 'package:scribe/src/capabilities/security/auth/crypto/digests.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:scribe/src/capabilities/security/auth/device/device_proof.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The journal of `auth`, which names a device token that did not match.
const Logger _log = Logger('auth');

/// What a sign-in learns about the device it comes from.
sealed class DeviceStanding {
  /// A standing, built by one of the three subclasses.
  const DeviceStanding();
}

/// A device this account trusts, whose token matched.
final class TrustedDevice extends DeviceStanding {
  /// The standing of [device].
  const TrustedDevice(this.device);

  /// The trusted device, as stored.
  final Device device;
}

/// A device this account never trusted, or whose trust ran out.
final class UnknownDevice extends DeviceStanding {
  /// The standing of a device not trusted.
  const UnknownDevice();
}

/// The identifier of a device this account knows, presented without its
/// token, or with a wrong one: someone took the identifier of a known
/// device.
final class ImpersonatedDevice extends DeviceStanding {
  /// The standing of a device whose token did not match.
  const ImpersonatedDevice();
}

/// The devices of the accounts, and the trust each has earned.
///
/// A device is trusted for [trustWindow] after a sign-in that proved it,
/// renewed at each sign-in from it. Its token is the only secret, compared
/// in constant time to the SHA-256 stored; what the client says about the
/// device otherwise is a signal against fraud, never a proof.
///
/// ```dart
/// final devices = Devices();
/// final (device, token) = await devices.trust(accountId, DeviceProof('device-0001'));
/// await devices.standing(accountId, DeviceProof('device-0001', token: token)); // TrustedDevice
/// ```
final class Devices {
  /// How long a device stays trusted without signing in.
  static const Duration trustWindow = Duration(days: 7);

  /// The most devices [of] answers for one account.
  static const int listed = 100;

  /// The source of the trust tokens, drawn from the system.
  static final Random _random = Random.secure();

  /// How [proof] stands for [accountId].
  ///
  /// A known device whose token is missing or wrong is logged and answers
  /// [ImpersonatedDevice]; a known device whose trust ran out answers
  /// [UnknownDevice], as does a device never seen.
  Future<DeviceStanding> standing(
    AccountId accountId,
    DeviceProof proof,
  ) async {
    final device = await _find(accountId, proof.id);
    if (device == null) return const UnknownDevice();
    final token = proof.token;
    if (token == null || !sameDigest(device.tokenHash, sha256Hex(token))) {
      _log.warning(
        'device token did not match',
        fields: {'account': accountId},
      );
      return const ImpersonatedDevice();
    }
    return Clock.now().isBefore(device.trustedUntil)
        ? TrustedDevice(device)
        : const UnknownDevice();
  }

  /// Trusts [proof] for [accountId] for [trustWindow], and answers the
  /// device and the new token to hand to the client.
  ///
  /// Every trust draws a new token of 32 random bytes, so the token the
  /// client held before stops working. Throws a [StateError] when the row
  /// cannot be written.
  Future<(Device, String)> trust(
    AccountId accountId,
    DeviceProof proof,
  ) async {
    final token = encodeBase64Url(
      List.generate(32, (_) => _random.nextInt(256)),
    );
    final now = Clock.now();
    final existing = await _find(accountId, proof.id);
    final device = DeviceDraft(
      id: existing?.id ?? DeviceId(Identifier.next()),
      accountId: accountId,
      key: proof.id,
      tokenHash: sha256Hex(token),
      trustedUntil: now.add(trustWindow),
      lastSeenAt: now,
    );
    final written = existing == null
        ? await deviceTable.insert(device)
        : await deviceTable.upsert(device);
    return switch (written) {
      Written(:final value) => (value, token),
      Rejected(:final refusal) => throw StateError(
        'A device could not be written: ${refusal.message}',
      ),
    };
  }

  /// The devices of [accountId], the most recently seen first, [listed] at
  /// most.
  Future<List<Device>> of(AccountId accountId) => deviceTable
      .where((o) => o.accountId.eq(accountId))
      .order((o) => o.lastSeenAt, descending: true)
      .limit(listed)
      .get();

  /// Removes the device [deviceId] of [accountId], and answers whether it
  /// existed.
  ///
  /// The sessions opened on it go with it, through the foreign key of
  /// `__sessions__`.
  Future<bool> remove(AccountId accountId, DeviceId deviceId) async =>
      switch (await deviceTable
          .where((o) => o.id.eq(deviceId)..accountId.eq(accountId))
          .delete()) {
        Written(:final value) => value > 0,
        Rejected() => false,
      };

  /// The device of [accountId] that the client calls [key], or null.
  Future<Device?> _find(AccountId accountId, String key) =>
      deviceTable.where((o) => o.accountId.eq(accountId)..key.eq(key)).one();
}
