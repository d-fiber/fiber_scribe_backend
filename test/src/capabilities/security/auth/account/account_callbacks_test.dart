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

import '../support/auth_harness.dart';

void main() {
  final user = testRole('user');
  final heard = <(String, String, String)>[];

  void listen() {
    AuthCapability.onAccountCreated(
      (event) async => heard.add(('created', event.method, event.role)),
    );
    AuthCapability.onSignedIn(
      (event) async => heard.add(('signedIn', event.method, event.role)),
    );
    AuthCapability.onPasswordChanged(
      (event) async => heard.add(('passwordChanged', event.method, event.role)),
    );
    AuthCapability.onBanned(
      (event) async => heard.add(('banned', event.method, event.role)),
    );
  }

  setUp(() async {
    await openAuth([user]);
    heard.clear();
  });
  tearDown(closeAuth);

  test('tells its callbacks what happened to an account, and how', () async {
    listen();
    final email = freshEmail();
    final device = freshDevice();
    final created =
        (await asRequest(
                  () => user.signUp.password(
                    email: email,
                    password: 'a good password',
                    device: device,
                  ),
                )
                as SignedIn)
            .session;
    final trusted = DeviceProof(device.id, token: created.deviceToken);
    await asRequest(
      () => user.signIn.password(
        email: email,
        password: 'a good password',
        device: trusted,
      ),
    );
    await user.passwords.change(
      AuthenticatedCaller(
        id: created.accountId,
        role: 'user',
        sessionId: created.sessionId,
      ),
      current: 'a good password',
      next: 'another password',
    );
    await AuthCapability.ban(created.accountId, reason: 'fraud');
    expect(heard, [
      ('created', 'password', 'user'),
      ('signedIn', 'password', 'user'),
      ('passwordChanged', 'password', 'user'),
      ('banned', 'ban', 'user'),
    ]);
  });

  test('signs up even when a callback fails, and runs the next one', () async {
    AuthCapability.onAccountCreated(
      (_) async => throw StateError('broken callback'),
    );
    listen();
    final result = await asRequest(
      () => user.signUp.password(
        email: freshEmail(),
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    expect(result, isA<SignedIn>());
    expect(heard, [('created', 'password', 'user')]);
  });

  test('carries no secret nor address, and reads back from JSON', () async {
    final events = <AccountEvent>[];
    AuthCapability.onAccountCreated((event) async => events.add(event));
    final email = freshEmail();
    await asRequest(
      () => user.signUp.password(
        email: email,
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    final json = events.single.toJson();
    expect(json.keys, unorderedEquals(['account_id', 'role', 'method']));
    expect(json.values, isNot(contains(email)));
    expect(AccountEvent.fromJson(json).toJson(), json);
  });

  test('forgets its callbacks on reset', () async {
    listen();
    await closeAuth();
    await openAuth([user]);
    await asRequest(
      () => user.signUp.password(
        email: freshEmail(),
        password: 'a good password',
        device: freshDevice(),
      ),
    );
    expect(heard, isEmpty);
  });
}
