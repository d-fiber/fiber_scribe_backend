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
import 'package:test/test.dart';

import '../../support/auth_harness.dart';

void main() {
  final user = testRole('user');

  setUp(() => openAuth([user]));
  tearDown(closeAuth);

  AuthenticatedCaller callerOf(SessionTokens session) => AuthenticatedCaller(
    id: session.accountId,
    role: 'user',
    sessionId: session.sessionId,
  );

  Future<(String, DeviceProof, SessionTokens)> signedUp() async {
    final email = freshEmail();
    final device = freshDevice();
    final session =
        (await asRequest(
                  () => user.signUp.password(
                    email: email,
                    password: 'the first password',
                    device: device,
                  ),
                )
                as SignedIn)
            .session;
    forgetSentMails();
    return (email, DeviceProof(device.id, token: session.deviceToken), session);
  }

  test(
    'resets a password through the link, and closes every session',
    () async {
      final (email, device, session) = await signedUp();
      expect(
        await asRequest(() => user.passwords.requestReset(email)),
        isA<Allowed>(),
      );
      final link = await lastResetLink();
      expect(sentMails(), hasLength(1));
      expect(
        await user.passwords.reset(link, 'the second password'),
        isA<Changed>(),
      );
      expect(
        await user.passwords.reset(link, 'the third password'),
        isA<ChangeRefused>(),
        reason: 'a link is spent once',
      );
      expect(await AuthCapability.refresh(session.refreshToken), isNull);
      expect(
        await asRequest(
          () => user.signIn.password(
            email: email,
            password: 'the first password',
            device: device,
          ),
        ),
        isA<SignInRefused>(),
      );
      expect(
        await asRequest(
          () => user.signIn.password(
            email: email,
            password: 'the second password',
            device: device,
          ),
        ),
        isA<ChallengeRequired>(),
        reason: 'a reset that first proves the address forgets the devices',
      );
    },
  );

  test('answers before the link of a known address is written', () async {
    final (email, _, _) = await signedUp();
    final answer = await asRequest(() => user.passwords.requestReset(email));
    final sentBeforeAnswer = sentMails().length;
    expect(answer, isA<Allowed>());
    expect(
      sentBeforeAnswer,
      0,
      reason: 'the answer must not wait for the link to be written and sent',
    );
    expect(await mailsOf(TokenPurpose.passwordReset), hasLength(1));
  });

  test('answers the same for an unknown address, and sends nothing', () async {
    expect(
      await asRequest(() => user.passwords.requestReset(freshEmail())),
      isA<Allowed>(),
    );
    expect(sentMails(), isEmpty);
  });

  test(
    'changes a password only with the current one, keeping the session asked',
    () async {
      final (_, _, session) = await signedUp();
      expect(
        await user.passwords.change(
          callerOf(session),
          current: 'wrong password',
          next: 'the second password',
        ),
        isA<ChangeRefused>(),
      );
      expect(
        await user.passwords.change(
          callerOf(session),
          current: 'the first password',
          next: 'the second password',
        ),
        isA<Changed>(),
      );
      expect(await AuthCapability.refresh(session.refreshToken), isNotNull);
    },
  );

  test('accepts only the last reset link sent', () async {
    final (email, _, _) = await signedUp();
    await asRequest(() => user.passwords.requestReset(email));
    final first = await lastResetLink();
    await asRequest(() => user.passwords.requestReset(email));
    final second = await lastResetLink(count: 2);
    expect(
      await user.passwords.reset(first, 'the second password'),
      isA<ChangeRefused>(),
    );
    expect(
      await user.passwords.reset(second, 'the second password'),
      isA<Changed>(),
    );
  });

  test('drops the reset links pending once the password changes', () async {
    final (email, _, session) = await signedUp();
    await asRequest(() => user.passwords.requestReset(email));
    final link = await lastResetLink();
    expect(
      await user.passwords.change(
        callerOf(session),
        current: 'the first password',
        next: 'the second password',
      ),
      isA<Changed>(),
    );
    expect(
      await user.passwords.reset(link, 'the third password'),
      isA<ChangeRefused>(),
    );
  });

  test(
    'blocks the changes of an account after five wrong current passwords',
    () async {
      final (_, _, session) = await signedUp();
      for (var attempt = 0; attempt < 5; attempt++) {
        await user.passwords.change(
          callerOf(session),
          current: 'a wrong password',
          next: 'the second password',
        );
      }
      expect(
        await user.passwords.change(
          callerOf(session),
          current: 'the first password',
          next: 'the second password',
        ),
        isA<ChangeRefused>().having(
          (refused) => refused.reason,
          'reason',
          ChangeRefusal.tooManyAttempts,
        ),
        reason: 'the right password is not even checked while blocked',
      );
    },
  );
}
