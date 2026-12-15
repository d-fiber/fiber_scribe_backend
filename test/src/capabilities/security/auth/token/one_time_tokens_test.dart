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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/token/one_time_tokens.dart';
import 'package:test/test.dart';

import '../support/auth_harness.dart';

void main() {
  final user = testRole('user');
  final tokens = OneTimeTokens('a-token-secret-of-at-least-32-characters!!');

  setUp(() => openAuth([user]));
  tearDown(closeAuth);

  Future<(PendingTokenId, String)> freshCode(String device) => tokens.code(
    role: 'user',
    purpose: TokenPurpose.emailSignIn,
    target: freshEmail(),
    deviceKey: device,
  );

  Future<PendingToken?> spend(PendingTokenId id, String code, String device) => tokens.spendCode(
    id,
    code,
    role: 'user',
    purposes: const {TokenPurpose.emailSignIn},
    deviceKey: device,
  );

  String wrongFor(String code) => code == '000000' ? '111111' : '000000';

  test('refuses the right code once its five attempts are counted', () async {
    final (id, code) = await freshCode('device-a');
    await pendingTokenTable.where((o) => o.id.eq(id)).update((o) => o.attempts(OneTimeTokens.maxAttempts));
    expect(
      await spend(id, code, 'device-a'),
      isNull,
      reason: 'a token whose attempts are spent compares no more secrets',
    );
  });

  test('compares at most five of the guesses sent at once', () async {
    final (id, code) = await freshCode('device-b');
    final guesses = [for (var i = 0; i < 30; i++) wrongFor(code), code];
    final answers = await Future.wait([
      for (final guess in guesses) spend(id, guess, 'device-b'),
    ]);
    expect(
      answers.whereType<PendingToken>(),
      isEmpty,
      reason: 'the right code came after thirty wrong guesses',
    );
    expect(await pendingTokenTable.find(id), isNull);
  });

  test('keeps a code tried from another device, uncounted', () async {
    final (id, code) = await freshCode('device-c');
    for (var i = 0; i < OneTimeTokens.maxAttempts; i++) {
      await spend(id, wrongFor(code), 'another-device');
    }
    expect((await pendingTokenTable.find(id))?.attempts, 0);
    expect(await spend(id, code, 'device-c'), isNotNull);
  });

  test('takes a right ticket however often it is checked at once', () async {
    final account = AccountId(Identifier.next());
    await accountTable.insert(
      AccountDraft(id: account, role: 'user', createdAt: Clock.now()),
    );
    final ticket = await tokens.ticket(
      role: 'user',
      purpose: TokenPurpose.secondFactor,
      accountId: account,
      deviceKey: 'device-d',
    );
    final checks = await Future.wait([
      for (var check = 0; check < 3 * OneTimeTokens.maxAttempts; check++)
        tokens.checkTicket(
          ticket,
          role: 'user',
          purposes: const {TokenPurpose.secondFactor},
          deviceKey: 'device-d',
        ),
    ]);
    expect(checks, everyElement(isNotNull));
  });
}
