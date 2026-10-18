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

import 'package:scribe/src/capabilities/security/auth/credential/passkey/webauthn/webauthn.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The passkeys of the accounts, as `__passkeys__` keeps them.
///
/// `AuthCapability.open` builds one for the server. A passkey is found by
/// the identifier its authenticator chose, unique among all accounts; its
/// counter only grows, so an authenticator cloned and used behind the
/// original is refused at its first use after the other.
///
/// ```dart
/// final passkey = await store.add(accountId, data, name: 'Phone');
/// await store.used(passkey, signCount: 12); // true
/// ```
final class PasskeyStore {
  /// The most passkeys one account keeps.
  static const int perAccount = 20;

  /// Keeps the passkey [data] carries for [accountId], named [name], and
  /// answers it, or null when its credential is already registered or the
  /// account holds [perAccount] passkeys.
  Future<Passkey?> add(
    AccountId accountId,
    AuthenticatorData data, {
    String? name,
  }) async {
    if ((await of(accountId)).length >= perAccount) return null;
    final written = await passkeyTable.insert(
      PasskeyDraft(
        id: PasskeyId(Identifier.next()),
        accountId: accountId,
        credentialId: data.credentialId!,
        publicKey: data.encodedKey!,
        algorithm: data.key!.algorithm,
        signCount: data.signCount,
        name: name,
        backedUp: data.isBackedUp,
      ),
    );
    return switch (written) {
      Written(:final value) => value,
      Rejected() => null,
    };
  }

  /// The passkey of the credential [credentialId], or null.
  Future<Passkey?> byCredential(String credentialId) =>
      passkeyTable.findByCredentialId(credentialId);

  /// Records a use of [passkey] that signed [signCount], and answers
  /// whether the count is believable.
  ///
  /// A passkey that counts must sign a count above the last one: one that
  /// does not means a copy of it signed in between. Most synced passkeys
  /// sign zero every time, which is accepted. The new count is written in
  /// the same statement that compares it, so two uses at once cannot both
  /// pass with one count.
  Future<bool> used(Passkey passkey, {required int signCount}) async {
    final counts = signCount > 0 || passkey.signCount > 0;
    final written = await passkeyTable
        .where((o) {
          o.id.eq(passkey.id);
          if (counts) o.signCount.lt(signCount);
          return o;
        })
        .update((o) => o.signCount(signCount)..lastUsedAt(Clock.now()));
    return switch (written) {
      Written(value: 1) => true,
      _ => false,
    };
  }

  /// The passkeys of [accountId], the most recently made first,
  /// [perAccount] at most.
  Future<List<Passkey>> of(AccountId accountId) => passkeyTable
      .where((o) => o.accountId.eq(accountId))
      .order((o) => o.createdAt, descending: true)
      .limit(perAccount)
      .get();

  /// Removes the passkey [id] of [accountId], and answers whether it
  /// existed.
  Future<bool> remove(AccountId accountId, PasskeyId id) async =>
      switch (await passkeyTable
          .where((o) => o.id.eq(id)..accountId.eq(accountId))
          .delete()) {
        Written(:final value) => value > 0,
        Rejected() => false,
      };
}
