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

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:test/test.dart';

import '../../../../messages/sms/support/fake_provider.dart';
import '../../support/auth_harness.dart';

const _leaked = 'correct horse battery';

(String, String) _split(String password) {
  final digest = sha1.convert(utf8.encode(password)).toString().toUpperCase();
  return (digest.substring(0, 5), digest.substring(5));
}

void main() {
  late FakeProvider range;
  final careful = AuthClientBuilder('careful')..rejectBreachedPasswords();
  final user = testRole('user');

  setUp(() async {
    range = await FakeProvider.start();
    final (prefix, suffix) = _split(_leaked);
    final (_, padded) = _split('a padded suffix');
    range.answers['/range/$prefix'] = (
      200,
      'AAAAABBBBBCCCCCDDDDDEEEEEFFFFF00000:3\r\n'
          '$suffix:52\r\n'
          '$padded:0',
    );
    AuthCapability.breachRange = range.uri;
    await openAuth([careful, user]);
  });
  tearDown(() async {
    await closeAuth();
    await range.close();
  });

  Future<SignInResult> signUp(AuthClient role, String password) => asRequest(
    () => role.signUp.password(
      email: freshEmail(),
      password: password,
      device: freshDevice(),
    ),
  );

  test(
    'refuses a leaked password, sending only the start of its hash',
    () async {
      final refused = await signUp(careful, _leaked);
      expect((refused as SignInRefused).reason, SignInRefusal.breachedPassword);
      final request = range.received.single;
      expect(request.uri.path, '/range/${_split(_leaked).$1}');
      expect(request.headers['add-padding'], 'true');
      expect(
        await signUp(careful, 'a password nobody leaked'),
        isA<SignedIn>(),
      );
    },
  );

  test('reads a padded suffix, counted zero, as not leaked', () async {
    expect(await signUp(careful, 'a padded suffix'), isA<SignedIn>());
  });

  test('asks nothing for a role that does not check', () async {
    expect(await signUp(user, _leaked), isA<SignedIn>());
    expect(range.received, isEmpty);
  });

  test('lets a password through when the service does not answer', () async {
    await range.close();
    expect(await signUp(careful, _leaked), isA<SignedIn>());
  });

  test(
    'refuses a leaked password at reset without spending the link',
    () async {
      final email = freshEmail();
      await asRequest(
        () => careful.signUp.password(
          email: email,
          password: 'a password nobody leaked',
          device: freshDevice(),
        ),
      );
      await asRequest(() => careful.passwords.requestReset(email));
      final link = await lastResetLink();
      final refused = await careful.passwords.reset(link, _leaked);
      expect((refused as ChangeRefused).reason, ChangeRefusal.breachedPassword);
      expect(
        await careful.passwords.reset(link, 'another unleaked one'),
        isA<Changed>(),
      );
    },
  );
}
