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

import 'dart:math';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../support/auth_harness.dart';

const String _password = 'a good password';

const String _notACode = 'not-a-code';

final Random _random = Random();

String _freshAddress() => '172.${16 + _random.nextInt(16)}.${_random.nextInt(256)}.${_random.nextInt(256)}';

Future<T> _from<T>(String ip, Future<T> Function() body) => RequestScope.run(
  RequestScope(requestId: Identifier.next(), ip: ip),
  body,
);

int _wrongCredentials(Iterable<Object> results) => results
    .where(
      (result) => switch (result) {
        SignInRefused(reason: SignInRefusal.invalidCredentials) => true,
        ChangeRefused(reason: ChangeRefusal.invalidCredentials) => true,
        _ => false,
      },
    )
    .length;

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

  Future<(String, DeviceProof, AuthenticatedCaller)> signedUp() async {
    final email = freshEmail();
    final device = freshDevice();
    final session =
        (await asRequest(
                  () => user.signUp.password(
                    email: email,
                    password: _password,
                    device: device,
                  ),
                )
                as SignedIn)
            .session;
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

  test('checks ten passwords at most of the sign-ins sent at once', () async {
    final (email, device, _) = await signedUp();
    final results = await Future.wait([
      for (var attempt = 0; attempt < 25; attempt++)
        asRequest(
          () => user.signIn.password(
            email: email,
            password: 'a wrong password',
            device: device,
          ),
        ),
    ]);
    expect(_wrongCredentials(results), lessThanOrEqualTo(10));
    expect(
      await asRequest(
        () => user.signIn.password(
          email: email,
          password: _password,
          device: device,
        ),
      ),
      isA<SignInRefused>().having(
        (refused) => refused.reason,
        'reason',
        SignInRefusal.tooManyAttempts,
      ),
    );
  });

  test('costs a successful sign-in nothing', () async {
    var (email, device, _) = await signedUp();
    for (var attempt = 1; attempt <= 15; attempt++) {
      final result = await asRequest(
        () => user.signIn.password(
          email: email,
          password: _password,
          device: device,
        ),
      );
      expect(
        result,
        isA<SignedIn>(),
        reason: 'sign-in $attempt with the right password',
      );
      device = DeviceProof(
        device.id,
        token: (result as SignedIn).session.deviceToken,
      );
    }
  });

  test(
    'checks five current passwords at most of changes sent at once',
    () async {
      final (_, _, caller) = await signedUp();
      final results = await Future.wait([
        for (var attempt = 0; attempt < 15; attempt++)
          asRequest(
            () => user.passwords.change(
              caller,
              current: 'a wrong password',
              next: 'another good password',
            ),
          ),
      ]);
      expect(_wrongCredentials(results), lessThanOrEqualTo(5));
    },
  );

  test('checks five passwords at most of proofs sent at once', () async {
    final (_, _, caller) = await signedUp();
    final results = await Future.wait([
      for (var attempt = 0; attempt < 15; attempt++)
        asRequest(
          () => user.reauthenticate.password(caller, 'a wrong password'),
        ),
    ]);
    expect(_wrongCredentials(results), lessThanOrEqualTo(5));
  });

  test('counts the changes and proofs of one address as sign-ins', () async {
    final callers = [
      for (var account = 0; account < 6; account++) (await signedUp()).$3,
    ];
    final ip = _freshAddress();
    final results = [
      for (final caller in callers) ...[
        await _from(
          ip,
          () => user.passwords.change(
            caller,
            current: 'a wrong password',
            next: 'another good password',
          ),
        ),
        await _from(
          ip,
          () => user.reauthenticate.password(caller, 'a wrong password'),
        ),
      ],
    ];
    expect(_wrongCredentials(results), 10);
    expect(
      results.last,
      isA<ChangeRefused>().having(
        (refused) => refused.reason,
        'reason',
        ChangeRefusal.tooManyAttempts,
      ),
      reason: 'the eleventh try from one address is over its sign-in limit',
    );
  });

  test('checks five first codes at most of an app confirmed at once', () async {
    final (_, _, caller) = await signedUp();
    await asRequest(() => user.mfa.enrollTotp(caller));
    final results = await Future.wait([
      for (var attempt = 0; attempt < 15; attempt++) asRequest(() => user.mfa.confirmTotp(caller, _notACode)),
    ]);
    expect(_wrongCredentials(results), lessThanOrEqualTo(5));
  });

  test('checks five second factors at most of the ones sent at once', () async {
    final (email, device, caller) = await signedUp();
    final started = await asRequest(() => user.mfa.enrollTotp(caller)) as TotpStarted;
    await asRequest(
      () => user.mfa.confirmTotp(
        caller,
        totpCodeOf(started.secret, clock.now()),
      ),
    );
    final pending =
        await asRequest(
              () => user.signIn.password(
                email: email,
                password: _password,
                device: device,
              ),
            )
            as MfaRequired;
    final results = await Future.wait([
      for (var attempt = 0; attempt < 15; attempt++)
        asRequest(
          () => user.signIn.secondFactor(
            challenge: pending.challenge,
            code: _notACode,
            device: device,
          ),
        ),
    ]);
    expect(_wrongCredentials(results), lessThanOrEqualTo(5));
  });
}
