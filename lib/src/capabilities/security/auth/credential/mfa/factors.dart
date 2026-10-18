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

import 'package:scribe/src/capabilities/security/auth/credential/mfa/recovery_codes.dart';
import 'package:scribe/src/capabilities/security/auth/credential/mfa/totp.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/digests.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/sealed_box.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/types/values/clock.dart';
import 'package:scribe/src/types/values/identifier.dart';

/// The second factors of the accounts: an authenticator app each, and its
/// recovery codes.
///
/// `AuthCapability.open` builds one for the server. The secret of an app is
/// sealed under a key derived from the token secret and bound to its
/// account; a recovery code is kept as an HMAC under the same secret, so a
/// copy of the tables gives neither.
///
/// ```dart
/// final factors = Factors(settings.tokenSecret);
/// final (secret, uri) = await factors.start(account, issuer: 'Fiber');
/// await factors.confirm(account.id, '123456'); // true once the app shows it
/// ```
final class Factors {
  /// The factors sealed and hashed under [tokenSecret].
  Factors(String tokenSecret)
    : _box = SealedBox(tokenSecret, 'totp v1'),
      _secret = tokenSecret;

  /// The box that seals the secrets of the apps.
  final SealedBox _box;

  /// The token secret of the server, the key of the HMAC of the recovery
  /// codes.
  final String _secret;

  /// Whether [accountId] has a confirmed authenticator app.
  Future<bool> enabled(AccountId accountId) async =>
      (await accountTotpTable.find(accountId))?.confirmedAt != null;

  /// Starts a new authenticator app for [account], named by [issuer], in
  /// place of an unconfirmed one, and answers its secret in base32 and the
  /// address its QR code carries.
  ///
  /// The app asks nothing at sign-in until [confirm] accepts a first code.
  /// Throws a [StateError] when the row cannot be written.
  Future<(String, Uri)> start(Account account, {required String issuer}) async {
    final secret = Totp.newSecret();
    final written = await accountTotpTable.upsert(
      AccountTotpDraft(
        accountId: account.id,
        secret: _box.seal(secret, _context(account.id)),
        lastStep: 0,
        createdAt: Clock.now(),
      ),
    );
    if (written case Rejected(:final refusal)) {
      throw StateError('A factor could not be written: ${refusal.message}');
    }
    final uri = Totp.uri(
      secret,
      issuer: issuer,
      label: account.email ?? account.phone ?? account.id,
    );
    return (uri.queryParameters['secret']!, uri);
  }

  /// Whether [code] is the current code of the unconfirmed app of
  /// [accountId], which it confirms when it is.
  Future<bool> confirm(AccountId accountId, String code) =>
      _accept(accountId, code, confirmed: false);

  /// Whether [code] is the current code of the confirmed app of
  /// [accountId], spent from now on.
  Future<bool> verify(AccountId accountId, String code) =>
      _accept(accountId, code, confirmed: true);

  /// A new set of recovery codes for [accountId], in place of the ones it
  /// had, as its owner reads them once.
  ///
  /// Throws a [StateError] when the rows cannot be written.
  Future<List<String>> newRecoveryCodes(AccountId accountId) async {
    final codes = RecoveryCodes.draw();
    await recoveryCodeTable.where((o) => o.accountId.eq(accountId)).delete();
    final written = await recoveryCodeTable.insertAll([
      for (final code in codes)
        RecoveryCodeDraft(
          id: RecoveryCodeId(Identifier.next()),
          accountId: accountId,
          codeHash: hmacHex(_secret, RecoveryCodes.normalize(code)!),
        ),
    ]);
    if (written case Rejected(:final refusal)) {
      throw StateError(
        'Recovery codes could not be written: ${refusal.message}',
      );
    }
    return codes;
  }

  /// Whether [code] is a recovery code of [accountId], which is spent:
  /// one statement removes it, so a code presented twice at once opens
  /// once.
  Future<bool> spendRecoveryCode(AccountId accountId, String code) async {
    final normalized = RecoveryCodes.normalize(code);
    if (normalized == null) return false;
    final removed = await recoveryCodeTable
        .where(
          (o) => o
            ..accountId.eq(accountId)
            ..codeHash.eq(hmacHex(_secret, normalized)),
        )
        .delete();
    return switch (removed) {
      Written(value: 1) => true,
      _ => false,
    };
  }

  /// How many recovery codes [accountId] has left.
  Future<int> recoveryCodesLeft(AccountId accountId) async =>
      (await recoveryCodeTable
              .where((o) => o.accountId.eq(accountId))
              .limit(RecoveryCodes.count)
              .get())
          .length;

  /// Removes the app and the recovery codes of [accountId].
  Future<void> remove(AccountId accountId) async {
    await accountTotpTable.where((o) => o.accountId.eq(accountId)).delete();
    await recoveryCodeTable.where((o) => o.accountId.eq(accountId)).delete();
  }

  /// Whether [code] is the current code of the app of [accountId] that is
  /// [confirmed] or not, and spends its step, confirming the app when it
  /// was not.
  ///
  /// The step is written only when it is later than the last one accepted,
  /// in the same statement, so a code is accepted once even when presented
  /// twice at once.
  Future<bool> _accept(
    AccountId accountId,
    String code, {
    required bool confirmed,
  }) async {
    final factor = await accountTotpTable.find(accountId);
    final sealed = factor?.secret;
    if (factor == null ||
        sealed == null ||
        (factor.confirmedAt != null) != confirmed) {
      return false;
    }
    final secret = _box.open(sealed, _context(accountId));
    if (secret == null) return false;
    final now = Clock.now();
    final step = Totp.matchingStep(secret, code, now);
    if (step == null || step <= factor.lastStep) return false;
    final spent = await accountTotpTable
        .where((o) => o.accountId.eq(accountId)..lastStep.lt(step))
        .update((o) {
          o.lastStep(step);
          if (!confirmed) o.confirmedAt(now);
          return o;
        });
    return switch (spent) {
      Written(value: 1) => true,
      _ => false,
    };
  }

  /// The associated data that binds a sealed secret to [accountId].
  static String _context(AccountId accountId) => 'account:$accountId';
}
