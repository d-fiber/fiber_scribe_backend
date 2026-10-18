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
  final failing = testRole('failing', failSignUp: true);
  final verified = testRole('verified', verifiedEmail: true);

  setUp(() => openAuth([user, admin, failing, verified]));
  tearDown(closeAuth);

  test(
    'creates the account, opens a session, and sends the email proof',
    () async {
      final email = freshEmail();
      final result = await asRequest(
        () => user.signUp.password(
          email: '  ${email.toUpperCase()} ',
          password: 'a good password',
          device: freshDevice(),
        ),
      );
      final signedIn = result as SignedIn;
      expect(signedIn.created, isTrue);
      expect(
        signUpCallers.last,
        isA<AuthenticatedCaller>()
            .having((caller) => caller.id, 'id', signedIn.session.accountId)
            .having((caller) => caller.role, 'role', 'user'),
        reason: 'onSignUp runs as the new account, so its owned rows are its',
      );
      final account = await accountTable.find(
        signedIn.session.accountId,
      );
      expect(
        (account?.email, account?.role, account?.emailVerifiedAt != null),
        (email, 'user', false),
      );
      final proof = sentMails().single;
      expect(proof.purpose, TokenPurpose.emailVerification);
      expect(await AuthCapability.verifyEmail(proof.secret), isTrue);
      expect(
        (await accountTable.find(
              signedIn.session.accountId,
            ))?.emailVerifiedAt !=
            null,
        isTrue,
      );
      expect(await AuthCapability.verifyEmail(proof.secret), isFalse);
    },
  );

  test(
    'gives each role its own account for the same address, and tells neither',
    () async {
      final email = freshEmail();
      final asUser = await asRequest(
        () => user.signUp.password(
          email: email,
          password: 'a good password',
          device: freshDevice(),
        ),
      );
      final asAdmin = await asRequest(
        () => admin.signUp.password(
          email: email,
          password: 'another password',
          device: freshDevice(),
        ),
      );
      expect(asAdmin, isA<SignedIn>(), reason: 'the address is free in admin');
      expect(
        (asAdmin as SignedIn).session.accountId,
        isNot((asUser as SignedIn).session.accountId),
      );
      final signedIn = await asRequest(
        () => admin.signIn.password(
          email: email,
          password: 'a good password',
          device: freshDevice(),
        ),
      );
      expect(
        (signedIn as SignInRefused).reason,
        SignInRefusal.invalidCredentials,
        reason: 'the password of the user account never opens the admin one',
      );
    },
  );

  test('refuses an address already in use, and a malformed one', () async {
    final email = freshEmail();
    await asRequest(
      () => user.signUp.password(
        email: email,
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    final taken = await asRequest(
      () => user.signUp.password(
        email: email,
        password: 'another password',
        device: freshDevice(),
      ),
    );
    expect((taken as SignInRefused).reason, SignInRefusal.unavailable);
    final malformed = await asRequest(
      () => user.signUp.password(
        email: 'not an email',
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    expect((malformed as SignInRefused).reason, SignInRefusal.invalidInput);
    final short = await asRequest(
      () => user.signUp.password(
        email: freshEmail(),
        password: 'short',
        device: freshDevice(),
      ),
    );
    expect((short as SignInRefused).reason, SignInRefusal.invalidInput);
  });

  test(
    'leaves no account behind when the project refuses the sign-up',
    () async {
      final email = freshEmail();
      await expectLater(
        asRequest(
          () => failing.signUp.password(
            email: email,
            password: 'a good password',
            device: freshDevice(),
          ),
        ),
        throwsStateError,
      );
      expect(
        await accountTable.where((o) => o.email.eq(email)).one(),
        isNull,
      );
    },
  );

  test('slows sign-ups for one address after three', () async {
    final email = freshEmail();
    SignInResult? last;
    for (var attempt = 0; attempt < 4; attempt++) {
      last = await asRequest(
        () => user.signUp.password(
          email: email,
          password: 'a good password',
          device: freshDevice(),
        ),
      );
    }
    expect((last! as SignInRefused).reason, SignInRefusal.tooManyAttempts);
  });

  Future<AccountId> signedUpAccount(String email) async {
    final result = await asRequest(
      () => user.signUp.password(
        email: email,
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    return (result as SignedIn).session.accountId;
  }

  test('proves only the address the link was sent to', () async {
    final email = freshEmail();
    final accountId = await signedUpAccount(email);
    final link = sentMails().single.secret;
    final moved = freshEmail();
    await accountTable
        .where((o) => o.id.eq(accountId))
        .update((o) => o.email(moved));
    expect(await AuthCapability.verifyEmail(link), isFalse);
    expect((await accountTable.find(accountId))?.emailVerifiedAt, isNull);
  });

  test('sends three email proofs a quarter of an hour at most', () async {
    final accountId = await signedUpAccount(freshEmail());
    final sent = [
      for (var request = 0; request < 3; request++)
        await AuthCapability.requestEmailVerification(accountId),
    ];
    expect(sent, [true, true, false], reason: 'the sign-up sent the first');
    final links = [
      for (final mail in sentMails())
        if (mail.purpose == TokenPurpose.emailVerification) mail.secret,
    ];
    expect(await AuthCapability.verifyEmail(links.first), isFalse);
    expect(await AuthCapability.verifyEmail(links.last), isTrue);
  });

  group('in a role that requires a verified email', () {
    Future<SignInResult> signUp(
      String email,
      DeviceProof device, {
      String password = 'a good password',
      Map<String, Object?> fields = const {'first_name': 'Ada'},
    }) => asRequest(
      () => verified.signUp.password(
        email: email,
        password: password,
        device: device,
        fields: fields,
      ),
    );

    test(
      'creates the account once the code is confirmed, with its password',
      () async {
        final email = freshEmail();
        final device = freshDevice();
        final pending = await signUp(email, device);
        expect(pending, isA<ChallengeRequired>());
        expect(
          await accountTable
              .where((o) => o.role.eq('verified')..email.eq(email))
              .one(),
          isNull,
          reason: 'nothing exists before the address is proven',
        );
        final code = sentMails().last;
        expect(
          (code.purpose, code.email, code.accountId),
          (
            TokenPurpose.signUp,
            email,
            null,
          ),
        );
        final created = await asRequest(
          () => verified.signIn.confirm(
            challenge: (pending as ChallengeRequired).challenge,
            code: code.secret,
            device: device,
          ),
        );
        expect((created as SignedIn).created, isTrue);
        expect(signUpFields.last, {'first_name': 'Ada'});
        final account = await accountTable.find(created.session.accountId);
        expect(account?.emailVerifiedAt, isNotNull);
        expect(
          await asRequest(
            () => verified.signIn.password(
              email: email,
              password: 'a good password',
              device: DeviceProof(
                device.id,
                token: created.session.deviceToken,
              ),
            ),
          ),
          isA<SignedIn>(),
        );
      },
    );

    test('answers a taken address the same, and tells its owner', () async {
      final email = freshEmail();
      final device = freshDevice();
      final pending = await signUp(email, device) as ChallengeRequired;
      await asRequest(
        () => verified.signIn.confirm(
          challenge: pending.challenge,
          code: sentMails().last.secret,
          device: device,
        ),
      );
      forgetSentMails();
      final again = await signUp(email, freshDevice(), password: 'another one');
      expect(again, isA<ChallengeRequired>());
      expect(sentMails(), isEmpty, reason: 'no code goes to a taken address');
      expect(sentNotices().map((n) => (n.kind, n.email)), [
        (AuthNoticeKind.accountExists, email),
      ]);
      expect(
        await asRequest(
          () => verified.signIn.confirm(
            challenge: (again as ChallengeRequired).challenge,
            code: '123456',
            device: freshDevice(),
          ),
        ),
        isA<SignInRefused>(),
      );
    });

    test('refuses fields that JSON cannot keep until the code', () async {
      final result = await signUp(
        freshEmail(),
        freshDevice(),
        fields: {'when': DateTime.now()},
      );
      expect((result as SignInRefused).reason, SignInRefusal.invalidInput);
    });
  });
}
