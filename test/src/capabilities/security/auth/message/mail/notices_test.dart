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
  final kiosk = AuthClientBuilder('kiosk')..trustNewDevices();
  final quiet = AuthClientBuilder('quiet')
    ..trustNewDevices()
    ..muteNotice(AuthNoticeKind.newDevice);

  setUp(() => openAuth([user, kiosk, quiet]));
  tearDown(closeAuth);

  Future<(String, DeviceProof)> signedUp(AuthClient role) async {
    final email = freshEmail();
    final device = freshDevice();
    final session =
        (await asRequest(
                  () => role.signUp.password(
                    email: email,
                    password: 'a good password',
                    device: device,
                  ),
                )
                as SignedIn)
            .session;
    forgetSentMails();
    return (email, DeviceProof(device.id, token: session.deviceToken));
  }

  Future<SignInResult> signIn(
    AuthClient role,
    String email,
    DeviceProof device,
  ) => RequestScope.run(
    RequestScope(
      requestId: Identifier.next(),
      ip: '198.51.100.${freshDevice().id.codeUnits.last % 200}',
      userAgent: 'Scribe/2.0 (notice test)',
    ),
    () => role.signIn.password(
      email: email,
      password: 'a good password',
      device: device,
    ),
  );

  test(
    'tells the owner of a session opened on a new device without code',
    () async {
      final (email, trusted) = await signedUp(kiosk);
      expect(await signIn(kiosk, email, freshDevice()), isA<SignedIn>());
      final notice = sentNotices().single;
      expect((notice.kind, notice.email), (AuthNoticeKind.newDevice, email));
      expect(notice.userAgent, 'Scribe/2.0 (notice test)');
      expect(notice.ip, startsWith('198.51.100.'));
      forgetSentMails();
      expect(await signIn(kiosk, email, trusted), isA<SignedIn>());
      expect(sentNotices(), isEmpty, reason: 'a trusted device is no news');
    },
  );

  test('sends no notice for a device a code just proved', () async {
    final (email, _) = await signedUp(user);
    final device = freshDevice();
    final pending = await signIn(user, email, device) as ChallengeRequired;
    final code = sentMails().last.secret;
    expect(
      await asRequest(
        () => user.signIn.confirm(
          challenge: pending.challenge,
          code: code,
          device: device,
        ),
      ),
      isA<SignedIn>(),
    );
    expect(sentNotices(), isEmpty);
  });

  test('keeps a muted notice quiet', () async {
    final (email, _) = await signedUp(quiet);
    expect(await signIn(quiet, email, freshDevice()), isA<SignedIn>());
    expect(sentNotices(), isEmpty);
  });

  test('tells the owner a password changed', () async {
    final (email, _) = await signedUp(user);
    await asRequest(() => user.passwords.requestReset(email));
    final link = await lastResetLink();
    expect(
      await user.passwords.reset(link, 'another good one'),
      isA<Changed>(),
    );
    expect(sentNotices().map((n) => (n.kind, n.email)), [
      (AuthNoticeKind.passwordChanged, email),
    ]);
  });
}
