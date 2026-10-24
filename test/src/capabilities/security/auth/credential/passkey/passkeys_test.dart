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
import 'package:test/test.dart';

import '../../support/auth_harness.dart';
import '../../support/virtual_authenticator.dart';

void main() {
  final user = testRole('user');

  setUp(() => openAuth([user]));
  tearDown(closeAuth);

  Future<(AuthenticatedCaller, VirtualAuthenticator)> registered() async {
    final session =
        (await asRequest(
                  () => user.signUp.password(
                    email: freshEmail(),
                    password: 'a good password',
                    device: freshDevice(),
                  ),
                )
                as SignedIn)
            .session;
    final caller = AuthenticatedCaller(
      id: session.accountId,
      role: 'user',
      sessionId: session.sessionId,
    );
    final authenticator = VirtualAuthenticator();
    final creation =
        await asRequest(() => user.passkeys.creationOptions(caller))
            as PasskeyCreation;
    expect(
      await asRequest(
        () => user.passkeys.register(
          caller,
          authenticator.create(creation.options),
          name: 'Phone',
        ),
      ),
      isA<Changed>(),
    );
    forgetSentMails();
    return (caller, authenticator);
  }

  Future<SignInResult> signIn(
    VirtualAuthenticator authenticator,
    DeviceProof device, {
    bool verified = true,
  }) async {
    final options =
        await asRequest(() => user.signIn.passkeyOptions(device: device))
            as PasskeyChallenge;
    return asRequest(
      () => user.signIn.passkey(
        credential: authenticator.get(options.options, verified: verified),
        device: device,
      ),
    );
  }

  test('adds a passkey, then signs in with it alone', () async {
    final (caller, authenticator) = await registered();
    final passkeys = await user.passkeys.of(AccountId(caller.id));
    expect(passkeys.single.name, 'Phone');
    authenticator.signCount = 1;
    final result = await signIn(authenticator, freshDevice());
    expect((result as SignedIn).session.accountId, caller.id);
    expect(sentNotices().single.kind, AuthNoticeKind.newDevice);
  });

  test(
    'refuses an answer from another origin, or without a verified user',
    () async {
      final (_, authenticator) = await registered();
      expect(
        await signIn(authenticator, freshDevice(), verified: false),
        isA<SignInRefused>(),
      );
      authenticator.origin = 'https://app.example.com.phishing.test';
      expect(await signIn(authenticator, freshDevice()), isA<SignInRefused>());
    },
  );

  test('refuses a challenge signed twice, or from another device', () async {
    final (_, authenticator) = await registered();
    final device = freshDevice();
    final options =
        await asRequest(() => user.signIn.passkeyOptions(device: device))
            as PasskeyChallenge;
    authenticator.signCount = 1;
    final answer = authenticator.get(options.options);
    expect(
      await asRequest(
        () => user.signIn.passkey(credential: answer, device: freshDevice()),
      ),
      isA<SignInRefused>(),
      reason: 'another device holds no such challenge',
    );
    expect(
      await asRequest(
        () => user.signIn.passkey(credential: answer, device: device),
      ),
      isA<SignedIn>(),
      reason: 'the answer from the wrong device spent nothing',
    );
    expect(
      await asRequest(
        () => user.signIn.passkey(credential: answer, device: device),
      ),
      isA<SignInRefused>(),
      reason: 'a challenge signs one sign-in',
    );
  });

  test('refuses a passkey whose counter went back', () async {
    final (_, authenticator) = await registered();
    authenticator.signCount = 5;
    expect(await signIn(authenticator, freshDevice()), isA<SignedIn>());
    authenticator.signCount = 4;
    expect(await signIn(authenticator, freshDevice()), isA<SignInRefused>());
  });

  test('asks no authenticator app of a passkey', () async {
    final (caller, authenticator) = await registered();
    final started =
        await asRequest(() => user.mfa.enrollTotp(caller)) as TotpStarted;
    final secret = <int>[];
    var buffer = 0;
    var bits = 0;
    for (final character in started.secret.split('')) {
      buffer =
          (buffer << 5) | 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'.indexOf(character);
      bits += 5;
      if (bits >= 8) {
        secret.add((buffer >> (bits - 8)) & 0xff);
        bits -= 8;
      }
    }
    await asRequest(
      () => user.mfa.confirmTotp(
        caller,
        Totp.codeAt(secret, Totp.stepAt(DateTime.now())),
      ),
    );
    authenticator.signCount = 1;
    expect(await signIn(authenticator, freshDevice()), isA<SignedIn>());
  });

  test('removes a passkey, which signs in no more', () async {
    final (caller, authenticator) = await registered();
    final passkey = (await user.passkeys.of(AccountId(caller.id))).single;
    expect(
      await asRequest(() => user.passkeys.remove(caller, passkey.id)),
      isA<Changed>(),
    );
    expect(sentNotices().single.kind, AuthNoticeKind.passkeyRemoved);
    authenticator.signCount = 1;
    expect(await signIn(authenticator, freshDevice()), isA<SignInRefused>());
  });

  test('answers malformed identifiers as no account and no passkey', () async {
    final (caller, _) = await registered();
    expect(await user.passkeys.of(const AccountId('not an id')), isEmpty);
    final removed = await asRequest(
      () => user.passkeys.remove(caller, const PasskeyId('0199')),
    );
    expect((removed as ChangeRefused).reason, ChangeRefusal.invalidInput);
    expect(await user.passkeys.of(AccountId(caller.id)), hasLength(1));
  });
}
