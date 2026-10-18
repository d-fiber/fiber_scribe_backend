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
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/types/values/clock.dart';

/// Bans [accountId] for [reason], until [until] or for good, closes its
/// sessions, and tells `AuthCapability.onBanned`; the work of
/// `AuthCapability.ban`.
///
/// A new ban replaces the one in force. Throws a [StateError] when the ban
/// cannot be written.
///
/// ```dart
/// await banAccount(accountId, reason: 'fraud', until: null);
/// ```
Future<void> banAccount(
  AccountId accountId, {
  required String reason,
  DateTime? until,
}) async {
  final written = await banTable.upsert(
    BanDraft(
      accountId: accountId,
      reason: reason,
      until: until,
      createdAt: Clock.now(),
    ),
  );
  if (written case Rejected(:final refusal)) {
    throw StateError('The ban could not be written: ${refusal.message}');
  }
  await AuthCapability.runtime.sessions.revokeAll(accountId);
  final account = await accountTable.find(accountId);
  if (account != null) {
    final callbacks = AuthCapability.callbacks;
    await callbacks.tell(callbacks.banned, accountId, account.role, 'ban');
  }
}

/// Lifts the ban of [accountId], if it has one; the work of
/// `AuthCapability.unban`.
Future<void> liftBan(AccountId accountId) async {
  await banTable.where((o) => o.accountId.eq(accountId)).delete();
}

/// The reason of the ban that holds on [account] now, or null when it is
/// not banned or its ban has ended.
Future<String?> banReasonOf(Account account) async {
  final ban = await banTable.find(account.id);
  return ban != null && banHoldsNow(ban) ? ban.reason : null;
}

/// Whether [ban] still holds now: it has no end, or its end is to come.
bool banHoldsNow(Ban ban) {
  final until = ban.until;
  return until == null || Clock.now().isBefore(until);
}
