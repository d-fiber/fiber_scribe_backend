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
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../support/auth_harness.dart';

const String _makerPassword = 'the password of the maker';

const String _ownerPassword = 'the password of the owner';

void main() {
  final user = testRole('user');
  late FixedClock clock;

  setUp(() async {
    await openAuth([user]);
    clock = FixedClock(DateTime.now().toUtc());
    Clock.use(clock.now);
  });
  tearDown(() async {
    Clock.reset();
    await closeAuth();
  });

  Future<(String, DeviceProof, SessionTokens)> madeWithApp({
    bool proven = false,
  }) async {
    final email = freshEmail();
    final device = freshDevice();
    final session =
        (await asRequest(
                  () => user.signUp.password(
                    email: email,
                    password: _makerPassword,
                    device: device,
                  ),
                )
                as SignedIn)
            .session;
    if (proven) {
      await accountTable.where((o) => o.id.eq(session.accountId)).update((o) => o.emailVerifiedAt(Clock.now()));
    }
    final caller = AuthenticatedCaller(
      id: session.accountId,
      role: 'user',
      sessionId: session.sessionId,
    );
    final started = await asRequest(() => user.mfa.enrollTotp(caller)) as TotpStarted;
    await asRequest(
      () => user.mfa.confirmTotp(
        caller,
        totpCodeOf(started.secret, clock.now()),
      ),
    );
    forgetSentMails();
    return (email, DeviceProof(device.id, token: session.deviceToken), session);
  }

  Future<AccountChange> resetByOwner(String email) async {
    await asRequest(() => user.passwords.requestReset(email));
    return user.passwords.reset(await lastResetLink(), _ownerPassword);
  }

  test(
    'drops what an account gained before its address was proven by a reset',
    () async {
      final (email, device, session) = await madeWithApp();
      expect(await resetByOwner(email), isA<Changed>());
      expect(await user.mfa.enabled(session.accountId), isFalse);
      expect(await AuthCapability.refresh(session.refreshToken), isNull);
      expect(
        await asRequest(
          () => user.signIn.password(
            email: email,
            password: _ownerPassword,
            device: device,
          ),
        ),
        isA<ChallengeRequired>(),
        reason: 'the device of the maker is no longer trusted',
      );
    },
  );

  test(
    'drops what an account gained before its address was proven by a code',
    () async {
      final (email, device, session) = await madeWithApp();
      final ownerDevice = freshDevice();
      final pending =
          await asRequest(
                () => user.signIn.emailCode(email: email, device: ownerDevice),
              )
              as ChallengeRequired;
      expect(
        await asRequest(
          () => user.signIn.confirm(
            challenge: pending.challenge,
            code: sentMails().last.secret,
            device: ownerDevice,
          ),
        ),
        isA<SignedIn>(),
        reason: 'the app of the maker no longer stands in the way',
      );
      expect(await AuthCapability.refresh(session.refreshToken), isNull);
      expect(
        await asRequest(
          () => user.signIn.password(
            email: email,
            password: _makerPassword,
            device: device,
          ),
        ),
        isA<SignInRefused>().having(
          (refused) => refused.reason,
          'reason',
          SignInRefusal.invalidCredentials,
        ),
      );
    },
  );

  test('keeps what an account with a proven address holds', () async {
    final (email, _, session) = await madeWithApp(proven: true);
    expect(await resetByOwner(email), isA<Changed>());
    expect(await user.mfa.enabled(session.accountId), isTrue);
  });

  test(
    'leaves no session to a sign-in of the maker under way while the owner proves the address',
    () async {
      Future<void> Function()? duringAdmission;
      final open = AuthClientBuilder('open')
        ..trustNewDevices()
        ..admits((account) async {
          final claim = duringAdmission;
          duringAdmission = null;
          await claim?.call();
          return const Admitted();
        });
      await closeAuth();
      await openAuth([open]);
      final email = freshEmail();
      final made =
          (await asRequest(
                    () => open.signUp.password(
                      email: email,
                      password: _makerPassword,
                      device: freshDevice(),
                    ),
                  )
                  as SignedIn)
              .session;
      await asRequest(() => open.passwords.requestReset(email));
      final link = await lastResetLink();
      duringAdmission = () async {
        expect(
          await open.passwords.reset(link, _ownerPassword),
          isA<Changed>(),
        );
      };
      final result = await asRequest(
        () => open.signIn.password(
          email: email,
          password: _makerPassword,
          device: freshDevice(),
        ),
      );
      expect(duringAdmission, isNull, reason: 'the owner reset meanwhile');
      expect(result, isA<SignInRefused>());
      expect(
        await open.sessions.of(made.accountId),
        isEmpty,
        reason: 'the maker must not keep a session in the claimed account',
      );
    },
  );
}
