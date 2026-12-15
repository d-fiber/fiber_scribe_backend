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
import 'package:test/test.dart';

import '../support/auth_harness.dart';

void main() {
  final user = testRole('user');

  setUp(() => openAuth([user]));
  tearDown(closeAuth);

  Future<ChallengeRequired> askCode(
    String email,
    DeviceProof device, {
    Map<String, Object?> fields = const {},
  }) async =>
      await asRequest(
            () => user.signIn.emailCode(
              email: email,
              device: device,
              fields: fields,
            ),
          )
          as ChallengeRequired;

  Future<SignInResult> confirm(
    ChallengeRequired pending,
    DeviceProof device,
  ) => asRequest(
    () => user.signIn.confirm(
      challenge: pending.challenge,
      code: sentMails().last.secret,
      device: device,
    ),
  );

  test('signs an account in with a code, and proves its address', () async {
    final email = freshEmail();
    final signedUp =
        await asRequest(
              () => user.signUp.password(
                email: email,
                password: 'a good password',
                device: freshDevice(),
              ),
            )
            as SignedIn;
    final device = freshDevice();
    final pending = await askCode(email, device);
    expect(sentMails().last.purpose, TokenPurpose.emailSignIn);
    final result = await confirm(pending, device);
    expect(
      ((result as SignedIn).created, result.session.accountId),
      (false, signedUp.session.accountId),
    );
    expect(
      (await accountTable.find(signedUp.session.accountId))?.emailVerifiedAt,
      isNotNull,
    );
  });

  test(
    'creates the account of a new address once its code is confirmed',
    () async {
      final email = freshEmail();
      final device = freshDevice();
      final pending = await askCode(
        email,
        device,
        fields: const {'first_name': 'Ada'},
      );
      expect(sentMails().last.purpose, TokenPurpose.signUp);
      final result = await confirm(pending, device);
      expect((result as SignedIn).created, isTrue);
      expect(signUpFields.last, {'first_name': 'Ada'});
      final account = await accountTable.find(result.session.accountId);
      expect((account?.email, account?.emailVerifiedAt != null), (email, true));
      expect(
        await asRequest(
          () => user.signIn.password(
            email: email,
            password: 'any password at all',
            device: freshDevice(),
          ),
        ),
        isA<SignInRefused>(),
        reason: 'an account made by code has no password',
      );
    },
  );

  test('refuses a code confirmed from another device', () async {
    final pending = await askCode(freshEmail(), freshDevice());
    expect(await confirm(pending, freshDevice()), isA<SignInRefused>());
  });

  test('sends five codes an hour to one address at most', () async {
    final email = freshEmail();
    for (var sent = 0; sent < 5; sent++) {
      await askCode(email, freshDevice());
    }
    final sixth = await asRequest(
      () => user.signIn.emailCode(email: email, device: freshDevice()),
    );
    expect((sixth as SignInRefused).reason, SignInRefusal.tooManyAttempts);
  });

  test('refuses a malformed address', () async {
    final result = await asRequest(
      () => user.signIn.emailCode(email: 'nope', device: freshDevice()),
    );
    expect((result as SignInRefused).reason, SignInRefusal.invalidInput);
  });
}
