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
import 'package:test/test.dart';

import '../support/auth_harness.dart';

void main() {
  final user = testRole('user');
  final admin = testRole('admin');

  setUp(() => openAuth([user, admin]));
  tearDown(closeAuth);

  Future<(String, DeviceProof)> signedUp({AuthClient? role}) async {
    final email = freshEmail();
    final device = freshDevice();
    final result = await asRequest(
      () => (role ?? user).signUp.password(
        email: email,
        password: 'a good password',
        device: device,
      ),
    );
    final session = (result as SignedIn).session;
    return (email, DeviceProof(device.id, token: session.deviceToken));
  }

  test('opens a session at once on a device trusted at sign-up', () async {
    final (email, device) = await signedUp();
    final result = await asRequest(
      () => user.signIn.password(
        email: email,
        password: 'a good password',
        device: device,
      ),
    );
    expect(result, isA<SignedIn>());
    expect(
      (result as SignedIn).session.deviceToken,
      isNot(device.token),
      reason: 'each sign-in renews the trust',
    );
  });

  test(
    'sends a code to a new device, and opens a session once it is confirmed',
    () async {
      final (email, _) = await signedUp();
      final device = freshDevice();
      final result = await asRequest(
        () => user.signIn.password(
          email: email,
          password: 'a good password',
          device: device,
        ),
      );
      final challenge = (result as ChallengeRequired).challenge;
      final code = sentMails()
          .lastWhere((m) => m.purpose == TokenPurpose.signIn)
          .secret;
      expect(
        await asRequest(
          () => user.signIn.confirm(
            challenge: challenge,
            code: '000000' == code ? '111111' : '000000',
            device: device,
          ),
        ),
        isA<SignInRefused>(),
      );
      expect(
        await asRequest(
          () => user.signIn.confirm(
            challenge: challenge,
            code: code,
            device: freshDevice(),
          ),
        ),
        isA<SignInRefused>(),
      );
      expect(
        await asRequest(
          () => user.signIn.confirm(
            challenge: challenge,
            code: code,
            device: device,
          ),
        ),
        isA<SignedIn>(),
      );
      expect(
        await asRequest(
          () => user.signIn.confirm(
            challenge: challenge,
            code: code,
            device: device,
          ),
        ),
        isA<SignInRefused>(),
        reason: 'a code is spent once',
      );
    },
  );

  test(
    'gives the same refusal for a wrong password, an unknown address and another role',
    () async {
      final (email, device) = await signedUp();
      final (adminEmail, adminDevice) = await signedUp(role: admin);
      for (final attempt in [
        () => user.signIn.password(
          email: email,
          password: 'a wrong password',
          device: device,
        ),
        () => user.signIn.password(
          email: freshEmail(),
          password: 'a good password',
          device: device,
        ),
        () => user.signIn.password(
          email: adminEmail,
          password: 'a good password',
          device: adminDevice,
        ),
      ]) {
        final result = await asRequest(attempt);
        expect(
          (result as SignInRefused).reason,
          SignInRefusal.invalidCredentials,
        );
      }
    },
  );

  test(
    'protects an account from repeated failures, right password included',
    () async {
      final (email, device) = await signedUp();
      for (var attempt = 0; attempt < 10; attempt++) {
        await asRequest(
          () => user.signIn.password(
            email: email,
            password: 'a wrong password',
            device: device,
          ),
        );
      }
      final result = await asRequest(
        () => user.signIn.password(
          email: email,
          password: 'a good password',
          device: device,
        ),
      );
      expect((result as SignInRefused).reason, SignInRefusal.tooManyAttempts);
      expect(result.retryAfter, isNotNull);
      expect(
        result.limiterUnavailable,
        isFalse,
        reason: 'a caller over its limit is answered 429, not 503',
      );
    },
  );

  test(
    'refuses every sign-in as unavailable while the limiter cannot count',
    () async {
      final (email, device) = await signedUp();
      useUnreachableLimiter();

      final result = await asRequest(
        () => user.signIn.password(
          email: email,
          password: 'a good password',
          device: device,
        ),
      );

      expect((result as SignInRefused).reason, SignInRefusal.tooManyAttempts);
      expect(
        result.limiterUnavailable,
        isTrue,
        reason: 'a limit that cannot count is answered 503, not 429',
      );
      expect(result.retryAfter, isNotNull);
    },
  );

  test(
    'refuses a banned account, with its reason, and closes its sessions',
    () async {
      final (email, device) = await signedUp();
      final session =
          (await asRequest(
                    () => user.signIn.password(
                      email: email,
                      password: 'a good password',
                      device: device,
                    ),
                  )
                  as SignedIn)
              .session;
      await AuthCapability.ban(session.accountId, reason: 'fraud');
      final result = await asRequest(
        () => user.signIn.password(
          email: email,
          password: 'a good password',
          device: device,
        ),
      );
      expect(
        ((result as SignInRefused).reason, result.detail),
        (SignInRefusal.banned, 'fraud'),
      );
      expect(await AuthCapability.callerOf(session.accessToken), isNull);
      expect(await AuthCapability.refresh(session.refreshToken), isNull);
      await AuthCapability.unban(session.accountId);
      final renewed = DeviceProof(device.id, token: session.deviceToken);
      expect(
        await asRequest(
          () => user.signIn.password(
            email: email,
            password: 'a good password',
            device: renewed,
          ),
        ),
        isA<SignedIn>(),
      );
    },
  );

  test(
    'refuses a sign-in banned while under way, and leaves it no session',
    () async {
      var banning = false;
      final watched = AuthClientBuilder('watched')
        ..admits((account) async {
          if (banning) {
            banning = false;
            await AuthCapability.ban(account.id, reason: 'fraud');
          }
          return const Admitted();
        });
      await closeAuth();
      await openAuth([watched]);
      final (email, device) = await signedUp(role: watched);
      final account = (await accountTable
          .where((o) => o.role.eq('watched')..email.eq(email))
          .one())!;
      banning = true;
      final result = await asRequest(
        () => watched.signIn.password(
          email: email,
          password: 'a good password',
          device: device,
        ),
      );
      expect(
        ((result as SignInRefused).reason, result.detail),
        (SignInRefusal.banned, 'fraud'),
      );
      expect(
        await watched.sessions.of(account.id),
        isEmpty,
        reason: 'a ban written during a sign-in must not miss its session',
      );
    },
  );

  test('refuses an account its role does not admit', () async {
    final closed = testRole(
      'closed',
      admission: const NotAdmitted('region_unavailable'),
    );
    await closeAuth();
    await openAuth([closed]);
    final result = await asRequest(
      () => closed.signUp.password(
        email: freshEmail(),
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    expect(
      ((result as SignInRefused).reason, result.detail),
      (SignInRefusal.notAdmitted, 'region_unavailable'),
    );
  });

  Future<String> challengeOf(String email, DeviceProof device) async {
    final result = await asRequest(
      () => user.signIn.password(
        email: email,
        password: 'a good password',
        device: device,
      ),
    );
    return (result as ChallengeRequired).challenge;
  }

  String lastCode() =>
      sentMails().lastWhere((m) => m.purpose == TokenPurpose.signIn).secret;

  test('removes a code at its fifth wrong guess', () async {
    final (email, _) = await signedUp();
    final device = freshDevice();
    final challenge = await challengeOf(email, device);
    final code = lastCode();
    final wrong = code == '000000' ? '111111' : '000000';
    for (var guess = 0; guess < 5; guess++) {
      await asRequest(
        () => user.signIn.confirm(
          challenge: challenge,
          code: wrong,
          device: device,
        ),
      );
    }
    expect(
      await asRequest(
        () => user.signIn.confirm(
          challenge: challenge,
          code: code,
          device: device,
        ),
      ),
      isA<SignInRefused>(),
      reason: 'five wrong guesses remove the code, the right one included',
    );
  });

  test('accepts only the last code sent to an account', () async {
    final (email, _) = await signedUp();
    final device = freshDevice();
    final first = await challengeOf(email, device);
    final firstCode = lastCode();
    final second = await challengeOf(email, device);
    expect(
      await asRequest(
        () => user.signIn.confirm(
          challenge: first,
          code: firstCode,
          device: device,
        ),
      ),
      isA<SignInRefused>(),
      reason: 'a newer code replaces the first one',
    );
    expect(
      await asRequest(
        () => user.signIn.confirm(
          challenge: second,
          code: lastCode(),
          device: device,
        ),
      ),
      isA<SignedIn>(),
    );
  });

  test('stops sending codes to an account after five in an hour', () async {
    final (email, _) = await signedUp();
    for (var sent = 0; sent < 5; sent++) {
      await challengeOf(email, freshDevice());
    }
    final sixth = await asRequest(
      () => user.signIn.password(
        email: email,
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    expect((sixth as SignInRefused).reason, SignInRefusal.tooManyAttempts);
    expect(sixth.retryAfter, isNotNull);
  });

  test('refuses a code once the account holds another address', () async {
    final (email, _) = await signedUp();
    final device = freshDevice();
    final challenge = await challengeOf(email, device);
    final code = lastCode();
    await accountTable
        .where((o) => o.role.eq('user')..email.eq(email))
        .update((o) => o.email(freshEmail()));
    expect(
      await asRequest(
        () => user.signIn.confirm(
          challenge: challenge,
          code: code,
          device: device,
        ),
      ),
      isA<SignInRefused>(),
    );
  });
}
