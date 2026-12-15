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
  final thrifty = testRole(
    'thrifty-${Identifier.next().substring(28)}',
    smsPerHour: 2,
  );
  final silent = testRole('silent', phonePrefixes: const []);
  final worded = AuthClientBuilder('worded')
    ..phonePrefix('+33')
    ..smsText((sms) => 'Ton code est ${sms.secret}.');

  setUp(() => openAuth([user, thrifty, silent, worded]));
  tearDown(closeAuth);

  Future<SignInResult> askCode(
    AuthClient role,
    String phone,
    DeviceProof device,
  ) => asRequest(() => role.signIn.phoneCode(phone: phone, device: device));

  Future<SignInResult> confirm(
    SignInResult pending,
    String phone,
    DeviceProof device,
  ) => asRequest(
    () => user.signIn.confirm(
      challenge: (pending as ChallengeRequired).challenge,
      code: lastSmsCode(phone),
      device: device,
    ),
  );

  test('creates the account of a new number, then signs it in', () async {
    final phone = freshPhone();
    final device = freshDevice();
    final pending = await askCode(user, phone, device);
    final sms = sentSms().single;
    expect(sms.to, phone);
    expect(
      sms.text,
      endsWith('@app.example.com #${lastSmsCode(phone)}'),
      reason: 'the code is bound to the site the phone offers it to',
    );
    final created = await confirm(pending, phone, device);
    expect((created as SignedIn).created, isTrue);
    final account = await accountTable.find(created.session.accountId);
    expect(
      (account?.phone, account?.phoneVerifiedAt != null, account?.email),
      (
        phone,
        true,
        null,
      ),
    );

    final again = await askCode(user, phone, freshDevice());
    final signedIn = await confirm(again, phone, freshDevice());
    expect(signedIn, isA<SignInRefused>(), reason: 'wrong device');
    final device2 = freshDevice();
    final third = await askCode(user, phone, device2);
    final opened = await confirm(third, phone, device2);
    expect(
      ((opened as SignedIn).created, opened.session.accountId),
      (false, created.session.accountId),
    );
  });

  test('reads a number however it is spaced', () async {
    final phone = freshPhone();
    final spaced =
        '${phone.substring(0, 3)} ${phone.substring(3, 4)} '
        '${phone.substring(4, 8)}-${phone.substring(8)}';
    final pending = await askCode(user, spaced, freshDevice());
    expect(pending, isA<ChallengeRequired>());
    expect(sentSms().single.to, phone);
  });

  test('texts no number outside the prefixes of its role', () async {
    for (final (role, phone) in [
      (user, '+447700900123'),
      (user, '06 12 34 56 78'),
      (silent, freshPhone()),
    ]) {
      final result = await askCode(role, phone, freshDevice());
      expect(
        (result as SignInRefused).reason,
        SignInRefusal.invalidInput,
        reason: '${role.name} $phone',
      );
    }
    expect(sentSms(), isEmpty);
  });

  test('sends three codes a quarter of an hour to one number', () async {
    final phone = freshPhone();
    for (var sent = 0; sent < 3; sent++) {
      await askCode(user, phone, freshDevice());
    }
    final fourth = await askCode(user, phone, freshDevice());
    expect((fourth as SignInRefused).reason, SignInRefusal.tooManyAttempts);
    expect(sentSms(), hasLength(3));
  });

  test('stops at the hourly budget of its role, whatever the number', () async {
    await askCode(thrifty, freshPhone(), freshDevice());
    await askCode(thrifty, freshPhone(), freshDevice());
    final third = await askCode(thrifty, freshPhone(), freshDevice());
    expect((third as SignInRefused).reason, SignInRefusal.tooManyAttempts);
    expect(sentSms(), hasLength(2));
  });

  test('words the SMS as its role says, the origin line kept', () async {
    final phone = freshPhone();
    await askCode(worded, phone, freshDevice());
    final code = lastSmsCode(phone);
    expect(
      sentSms().single.text,
      'Ton code est $code.\n\n@app.example.com #$code',
    );
  });
}
