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

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/security/auth/credential/mfa/totp.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../support/auth_harness.dart';

void main() {
  final user = testRole('user');
  final staff = AuthClientBuilder('staff')..requireMfa();
  late FixedClock clock;

  setUp(() async {
    await openAuth([user, staff]);
    clock = FixedClock(DateTime.now().toUtc());
    Clock.use(clock.now);
  });
  tearDown(() async {
    Clock.reset();
    await closeAuth();
  });

  String codeOf(String secret) => totpCodeOf(secret, clock.now());

  Future<(String, DeviceProof, AuthenticatedCaller)> signedUp() async {
    final email = freshEmail();
    final device = freshDevice();
    final session =
        (await asRequest(
                  () => user.signUp.password(
                    email: email,
                    password: 'a good password',
                    device: device,
                  ),
                )
                as SignedIn)
            .session;
    forgetSentMails();
    return (
      email,
      DeviceProof(device.id, token: session.deviceToken),
      AuthenticatedCaller(
        id: session.accountId,
        role: 'user',
        sessionId: session.sessionId,
      ),
    );
  }

  Future<String> enrolled(AuthenticatedCaller caller) async {
    final started =
        await asRequest(() => user.mfa.enrollTotp(caller)) as TotpStarted;
    final issued =
        await asRequest(
              () => user.mfa.confirmTotp(caller, codeOf(started.secret)),
            )
            as RecoveryCodesIssued;
    expect(issued.codes, hasLength(10));
    clock.advance(Totp.period);
    return started.secret;
  }

  Future<SignInResult> signIn(String email, DeviceProof device) => asRequest(
    () => user.signIn.password(
      email: email,
      password: 'a good password',
      device: device,
    ),
  );

  test(
    'asks the code of the app at each sign-in once it is confirmed',
    () async {
      final (email, device, caller) = await signedUp();
      final secret = await enrolled(caller);
      expect(sentNotices().single.kind, AuthNoticeKind.mfaEnabled);
      final pending = await signIn(email, device) as MfaRequired;
      expect(
        await asRequest(
          () => user.signIn.secondFactor(
            challenge: pending.challenge,
            code: '000000' == codeOf(secret) ? '111111' : '000000',
            device: device,
          ),
        ),
        isA<SignInRefused>(),
      );
      final code = codeOf(secret);
      expect(
        await asRequest(
          () => user.signIn.secondFactor(
            challenge: pending.challenge,
            code: code,
            device: device,
          ),
        ),
        isA<SignedIn>(),
        reason: 'a wrong code left the challenge in place',
      );
      final again = await signIn(email, device) as MfaRequired;
      expect(
        await asRequest(
          () => user.signIn.secondFactor(
            challenge: again.challenge,
            code: code,
            device: device,
          ),
        ),
        isA<SignInRefused>(),
        reason: 'a code is spent once',
      );
    },
  );

  test('takes a recovery code once, and tells the owner', () async {
    final (email, device, caller) = await signedUp();
    final started =
        await asRequest(() => user.mfa.enrollTotp(caller)) as TotpStarted;
    final codes =
        (await asRequest(
                  () => user.mfa.confirmTotp(caller, codeOf(started.secret)),
                )
                as RecoveryCodesIssued)
            .codes;
    forgetSentMails();
    final pending = await signIn(email, device) as MfaRequired;
    expect(
      await asRequest(
        () => user.signIn.secondFactor(
          challenge: pending.challenge,
          code: codes.first.toLowerCase(),
          device: device,
        ),
      ),
      isA<SignedIn>(),
    );
    expect(sentNotices().single.kind, AuthNoticeKind.recoveryCodeUsed);
    expect(await user.mfa.recoveryCodesLeft(AccountId(caller.id)), 9);
    final next = await signIn(email, device) as MfaRequired;
    expect(
      await asRequest(
        () => user.signIn.secondFactor(
          challenge: next.challenge,
          code: codes.first,
          device: device,
        ),
      ),
      isA<SignInRefused>(),
    );
  });

  test('refuses a ticket from another device', () async {
    final (email, device, caller) = await signedUp();
    final secret = await enrolled(caller);
    final pending = await signIn(email, device) as MfaRequired;
    expect(
      await asRequest(
        () => user.signIn.secondFactor(
          challenge: pending.challenge,
          code: codeOf(secret),
          device: freshDevice(),
        ),
      ),
      isA<SignInRefused>(),
    );
  });

  test(
    'makes an account of a role that requires it add an app first',
    () async {
      final email = freshEmail();
      final device = freshDevice();
      final enrolment =
          await asRequest(
                () => staff.signUp.password(
                  email: email,
                  password: 'a good password',
                  device: device,
                ),
              )
              as MfaEnrollmentRequired;
      expect(enrolment.uri.scheme, 'otpauth');
      expect(enrolment.uri.queryParameters['issuer'], 'app.example.com');
      final opened =
          await asRequest(
                () => staff.signIn.secondFactor(
                  challenge: enrolment.challenge,
                  code: codeOf(enrolment.secret),
                  device: device,
                ),
              )
              as SignedIn;
      expect(opened.recoveryCodes, hasLength(10));
      clock.advance(Totp.period);
      expect(
        await asRequest(
          () => staff.signIn.password(
            email: email,
            password: 'a good password',
            device: DeviceProof(device.id, token: opened.session.deviceToken),
          ),
        ),
        isA<MfaRequired>(),
      );
    },
  );

  test(
    'keeps one app at a time, and signs in without it once removed',
    () async {
      final (email, device, caller) = await signedUp();
      await enrolled(caller);
      final second = await asRequest(() => user.mfa.enrollTotp(caller));
      expect((second as ChangeRefused).reason, ChangeRefusal.unavailable);
      expect(await asRequest(() => user.mfa.disable(caller)), isA<Changed>());
      expect(await user.mfa.enabled(AccountId(caller.id)), isFalse);
      expect(await signIn(email, device), isA<SignedIn>());
    },
  );

  test('replaces the recovery codes, the old ones spent for good', () async {
    final (email, device, caller) = await signedUp();
    final started =
        await asRequest(() => user.mfa.enrollTotp(caller)) as TotpStarted;
    final old =
        (await asRequest(
                  () => user.mfa.confirmTotp(caller, codeOf(started.secret)),
                )
                as RecoveryCodesIssued)
            .codes;
    final fresh =
        (await asRequest(() => user.mfa.newRecoveryCodes(caller))
                as RecoveryCodesIssued)
            .codes;
    expect(fresh, hasLength(10));
    expect(fresh.toSet().intersection(old.toSet()), isEmpty);
    expect(await user.mfa.recoveryCodesLeft(AccountId(caller.id)), 10);
    Future<SignInResult> secondFactor(String code) async {
      final pending = await signIn(email, device) as MfaRequired;
      return asRequest(
        () => user.signIn.secondFactor(
          challenge: pending.challenge,
          code: code,
          device: device,
        ),
      );
    }

    expect(await secondFactor(old.first), isA<SignInRefused>());
    expect(await secondFactor(fresh.first), isA<SignedIn>());
  });

  test('refuses new recovery codes without an app or a recent proof', () async {
    final (_, _, caller) = await signedUp();
    final none = await asRequest(() => user.mfa.newRecoveryCodes(caller));
    expect((none as ChangeRefused).reason, ChangeRefusal.invalidInput);
    await enrolled(caller);
    clock.advance(const Duration(minutes: 11));
    final stale = await asRequest(() => user.mfa.newRecoveryCodes(caller));
    expect(
      (stale as ChangeRefused).reason,
      ChangeRefusal.reauthenticationRequired,
    );
    final stranger = AuthenticatedCaller(
      id: caller.id,
      role: 'user',
      sessionId: Identifier.next(),
    );
    final forged = await asRequest(() => user.mfa.newRecoveryCodes(stranger));
    expect((forged as ChangeRefused).reason, ChangeRefusal.invalidCredentials);
  });

  test(
    'answers a malformed account identifier as an account without app',
    () async {
      expect(await user.mfa.enabled(const AccountId('0199')), isFalse);
      expect(await user.mfa.recoveryCodesLeft(const AccountId('0199')), 0);
    },
  );
}
