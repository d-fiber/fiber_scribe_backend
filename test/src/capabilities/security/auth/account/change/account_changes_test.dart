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
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../support/auth_harness.dart';

void main() {
  final user = testRole('user');
  final admin = testRole('admin');
  late FixedClock clock;

  setUp(() async {
    await openAuth([user, admin]);
    clock = FixedClock(DateTime.now().toUtc());
    Clock.use(clock.now);
  });
  tearDown(() async {
    Clock.reset();
    await closeAuth();
  });

  Future<(String, AuthenticatedCaller, SessionTokens)> signedUp() async {
    final email = freshEmail();
    final session =
        (await asRequest(
                  () => user.signUp.password(
                    email: email,
                    password: 'a good password',
                    device: freshDevice(),
                  ),
                )
                as SignedIn)
            .session;
    forgetSentMails();
    return (
      email,
      AuthenticatedCaller(
        id: session.accountId,
        role: 'user',
        sessionId: session.sessionId,
      ),
      session,
    );
  }

  String lastCodeTo(String email) =>
      sentMails().lastWhere((mail) => mail.email == email).secret;

  test('asks for a recent proof, then takes the password as one', () async {
    final (_, caller, _) = await signedUp();
    clock.advance(const Duration(minutes: 11));
    final stale = await asRequest(
      () => user.account.requestEmailChange(caller, freshEmail()),
    );
    expect(
      (stale as ChangeRefused).reason,
      ChangeRefusal.reauthenticationRequired,
    );
    expect(
      await asRequest(() => user.reauthenticate.password(caller, 'wrong one')),
      isA<ChangeRefused>(),
    );
    expect(
      await asRequest(
        () => user.reauthenticate.password(caller, 'a good password'),
      ),
      isA<Changed>(),
    );
    expect(
      await asRequest(
        () => user.account.requestEmailChange(caller, freshEmail()),
      ),
      isA<CodeSent>(),
    );
  });

  test('takes a code sent to the owner as a proof', () async {
    final (email, caller, _) = await signedUp();
    clock.advance(const Duration(minutes: 11));
    final sent =
        await asRequest(() => user.reauthenticate.sendCode(caller)) as CodeSent;
    expect(sentMails().last.purpose, TokenPurpose.reauthentication);
    expect(
      await asRequest(
        () => user.reauthenticate.confirm(
          caller,
          sent.challenge,
          lastCodeTo(email),
        ),
      ),
      isA<Changed>(),
    );
    expect(await asRequest(() => user.account.delete(caller)), isA<Changed>());
  });

  test('sends a proof by SMS within the limits of the number', () async {
    final phone = freshPhone();
    final device = freshDevice();
    final pending =
        await asRequest(
              () => user.signIn.phoneCode(phone: phone, device: device),
            )
            as ChallengeRequired;
    final session =
        (await asRequest(
                  () => user.signIn.confirm(
                    challenge: pending.challenge,
                    code: lastSmsCode(phone),
                    device: device,
                  ),
                )
                as SignedIn)
            .session;
    final caller = AuthenticatedCaller(
      id: session.accountId,
      role: 'user',
      sessionId: session.sessionId,
    );
    final sent = [
      for (var proof = 0; proof < 3; proof++)
        await asRequest(() => user.reauthenticate.sendCode(caller)),
    ];
    expect(sent.take(2), everyElement(isA<CodeSent>()));
    expect(
      sent.last,
      isA<ChangeRefused>().having(
        (refused) => refused.reason,
        'reason',
        ChangeRefusal.tooManyAttempts,
      ),
      reason: 'a number receives three codes a quarter of an hour',
    );
    expect(sentSms().where((sms) => sms.to == phone), hasLength(3));
  });

  test(
    'moves the account to a proven email, tells the old one, closes the others',
    () async {
      final email = freshEmail();
      final device = freshDevice();
      final mine =
          (await asRequest(
                    () => user.signUp.password(
                      email: email,
                      password: 'a good password',
                      device: device,
                    ),
                  )
                  as SignedIn)
              .session;
      final other =
          (await asRequest(
                    () => user.signIn.password(
                      email: email,
                      password: 'a good password',
                      device: DeviceProof(device.id, token: mine.deviceToken),
                    ),
                  )
                  as SignedIn)
              .session;
      forgetSentMails();
      final caller = AuthenticatedCaller(
        id: mine.accountId,
        role: 'user',
        sessionId: mine.sessionId,
      );
      final next = freshEmail();
      final sent =
          await asRequest(() => user.account.requestEmailChange(caller, next))
              as CodeSent;
      expect(sentMails().last.purpose, TokenPurpose.emailChange);
      expect(
        await asRequest(
          () => user.account.confirmEmailChange(
            caller,
            sent.challenge,
            lastCodeTo(next),
          ),
        ),
        isA<Changed>(),
      );
      final account = await accountTable.find(mine.accountId);
      expect((account?.email, account?.emailVerifiedAt != null), (next, true));
      expect(sentNotices().map((n) => (n.kind, n.email)), [
        (AuthNoticeKind.emailChanged, email),
      ]);
      expect(await AuthCapability.refresh(other.refreshToken), isNull);
      expect(await AuthCapability.refresh(mine.refreshToken), isNotNull);
    },
  );

  test('refuses an email another account of the role holds', () async {
    final (taken, _, _) = await signedUp();
    final (_, caller, _) = await signedUp();
    final result = await asRequest(
      () => user.account.requestEmailChange(caller, taken),
    );
    expect((result as ChangeRefused).reason, ChangeRefusal.unavailable);
  });

  test('stops sending codes to one new email after five an hour', () async {
    final target = freshEmail();
    final results = <AccountChange>[];
    for (var i = 0; i < 6; i++) {
      final (_, caller, _) = await signedUp();
      results.add(
        await asRequest(() => user.account.requestEmailChange(caller, target)),
      );
    }
    expect(
      results.take(5),
      everyElement(isA<CodeSent>()),
      reason: 'five codes may go to one address in an hour',
    );
    expect(
      (results.last as ChangeRefused).reason,
      ChangeRefusal.tooManyAttempts,
    );
  });

  test(
    'refuses an email change as unavailable while the limiter cannot count',
    () async {
      final (_, caller, _) = await signedUp();
      useUnreachableLimiter();

      final result = await asRequest(
        () => user.account.requestEmailChange(caller, freshEmail()),
      );

      expect(
        (result as ChangeRefused).reason,
        ChangeRefusal.tooManyAttempts,
      );
      expect(result.limiterUnavailable, isTrue);
      expect(result.retryAfter, isNotNull);
      expect(sentMails(), isEmpty, reason: 'no code leaves while uncounted');
    },
  );

  test('refuses a code confirmed on another session', () async {
    final (_, caller, _) = await signedUp();
    final (_, stranger, _) = await signedUp();
    final next = freshEmail();
    final sent =
        await asRequest(() => user.account.requestEmailChange(caller, next))
            as CodeSent;
    final result = await asRequest(
      () => user.account.confirmEmailChange(
        stranger,
        sent.challenge,
        lastCodeTo(next),
      ),
    );
    expect((result as ChangeRefused).reason, ChangeRefusal.invalidCredentials);
  });

  test('gives an account a proven phone, and tells its email', () async {
    final (email, caller, _) = await signedUp();
    final phone = freshPhone();
    final sent =
        await asRequest(() => user.account.requestPhoneChange(caller, phone))
            as CodeSent;
    expect(
      await asRequest(
        () => user.account.confirmPhoneChange(
          caller,
          sent.challenge,
          lastSmsCode(phone),
        ),
      ),
      isA<Changed>(),
    );
    final account = await accountTable.find(AccountId(caller.id));
    expect((account?.phone, account?.phoneVerifiedAt != null), (phone, true));
    expect(sentNotices().single.email, email);
    expect(sentNotices().single.kind, AuthNoticeKind.phoneChanged);
  });

  test('deletes the account and everything that hangs on it', () async {
    final (_, caller, session) = await signedUp();
    final deleted = <String>[];
    AuthCapability.onAccountDeleted(
      (event) async => deleted.add(event.accountId),
    );
    expect(await asRequest(() => user.account.delete(caller)), isA<Changed>());
    expect(await accountTable.find(AccountId(caller.id)), isNull);
    expect(deleted, [caller.id]);
    expect(await AuthCapability.refresh(session.refreshToken), isNull);
    expect(await AuthCapability.callerOf(session.accessToken), isNull);
  });

  test('sets a password on an account made by a code', () async {
    final email = freshEmail();
    final device = freshDevice();
    final pending =
        await asRequest(
              () => user.signIn.emailCode(email: email, device: device),
            )
            as ChallengeRequired;
    final session =
        (await asRequest(
                  () => user.signIn.confirm(
                    challenge: pending.challenge,
                    code: lastCodeTo(email),
                    device: device,
                  ),
                )
                as SignedIn)
            .session;
    final caller = AuthenticatedCaller(
      id: session.accountId,
      role: 'user',
      sessionId: session.sessionId,
    );
    expect(
      await asRequest(() => user.passwords.set(caller, 'my first password')),
      isA<Changed>(),
    );
    expect(
      await asRequest(
        () => user.signIn.password(
          email: email,
          password: 'my first password',
          device: DeviceProof(device.id, token: session.deviceToken),
        ),
      ),
      isA<SignedIn>(),
    );
  });

  test('refuses a caller of another role, or without a session', () async {
    final (_, caller, _) = await signedUp();
    for (final stranger in [
      AuthenticatedCaller(
        id: caller.id,
        role: 'admin',
        sessionId: caller.sessionId,
      ),
      AuthenticatedCaller(id: caller.id, role: 'user'),
    ]) {
      final result = await asRequest(() => user.account.delete(stranger));
      expect(
        (result as ChangeRefused).reason,
        ChangeRefusal.invalidCredentials,
        reason: '${stranger.role} ${stranger.sessionId}',
      );
    }
    expect(await accountTable.find(AccountId(caller.id)), isNotNull);
  });
}
