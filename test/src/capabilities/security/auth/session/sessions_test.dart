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
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../support/auth_harness.dart';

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

  Future<SessionTokens> session() async =>
      (await asRequest(
                () => user.signUp.password(
                  email: freshEmail(),
                  password: 'a good password',
                  device: freshDevice(),
                ),
              )
              as SignedIn)
          .session;

  test('turns the refresh token at each use', () async {
    final first = await session();
    final second = await AuthCapability.refresh(first.refreshToken);
    expect(second?.refreshToken, isNot(first.refreshToken));
    expect(
      (await AuthCapability.refresh(second!.refreshToken))?.sessionId,
      first.sessionId,
    );
  });

  test(
    'answers a retried refresh the same within the grace, without a second session',
    () async {
      final first = await session();
      final answer = await AuthCapability.refresh(first.refreshToken);
      clock.advance(const Duration(seconds: 10));
      final retried = await AuthCapability.refresh(first.refreshToken);
      expect(retried?.refreshToken, answer?.refreshToken);
      expect(await AuthCapability.refresh(answer!.refreshToken), isNotNull);
    },
  );

  test(
    'revokes the whole session when an old refresh token comes back later',
    () async {
      final first = await session();
      final second = await AuthCapability.refresh(first.refreshToken);
      clock.advance(const Duration(seconds: 16));
      expect(await AuthCapability.refresh(first.refreshToken), isNull);
      expect(
        await AuthCapability.refresh(second!.refreshToken),
        isNull,
        reason: 'the thief and the owner both lose it',
      );
    },
  );

  test('proves the caller of a valid access token, until signed out', () async {
    final tokens = await session();
    expect(
      await AuthCapability.callerOf(tokens.accessToken),
      isA<AuthenticatedCaller>()
          .having((c) => c.id, 'id', tokens.accountId)
          .having((c) => c.role, 'role', 'user')
          .having((c) => c.sessionId, 'sessionId', tokens.sessionId)
          .having(
            (c) => c.expiresAt,
            'expiresAt',
            tokens.accessExpiresAt.toUtc().copyWith(
              millisecond: 0,
              microsecond: 0,
            ),
          ),
    );
    await AuthCapability.signOut(tokens.sessionId);
    expect(await AuthCapability.callerOf(tokens.accessToken), isNull);
    expect(await AuthCapability.callerOf('garbage'), isNull);
  });

  test('refuses an access token once expired', () async {
    final tokens = await session();
    clock.advance(const Duration(minutes: 16));
    expect(await AuthCapability.callerOf(tokens.accessToken), isNull);
  });

  test(
    'refuses the access token of a role the server no longer declares',
    () async {
      final tokens = await session();
      await closeAuth();
      await openAuth([testRole('admin')]);
      expect(await AuthCapability.callerOf(tokens.accessToken), isNull);
    },
  );

  test('lists and removes the devices of its own role only', () async {
    final other = testRole('other');
    final tokens = await session();
    final devices = await user.devices.of(tokens.accountId);
    expect(devices, hasLength(1));
    expect(await other.devices.of(tokens.accountId), isEmpty);
    expect(
      await other.devices.remove(tokens.accountId, devices.single.id),
      isFalse,
    );
    expect(
      await user.devices.remove(tokens.accountId, devices.single.id),
      isTrue,
    );
    expect(
      await AuthCapability.refresh(tokens.refreshToken),
      isNull,
      reason: 'the sessions of the device close with it',
    );
  });

  test(
    'leaves the sessions on the device of another account open when asked to remove it',
    () async {
      final mine = await session();
      final theirs = await session();
      final theirDevice = (await user.devices.of(theirs.accountId)).single;
      expect(
        await user.devices.remove(mine.accountId, theirDevice.id),
        isFalse,
      );
      expect(
        await AuthCapability.refresh(theirs.refreshToken),
        isNotNull,
        reason: 'a device of another account keeps its sessions',
      );
      expect(await user.devices.of(theirs.accountId), hasLength(1));
    },
  );

  test('answers a malformed device identifier as no device', () async {
    final tokens = await session();
    expect(
      await user.devices.remove(tokens.accountId, const DeviceId('0199')),
      isFalse,
    );
    expect(
      await user.devices.remove(
        const AccountId('0199'),
        (await user.devices.of(tokens.accountId)).single.id,
      ),
      isFalse,
    );
    expect(await user.devices.of(const AccountId('not an id')), isEmpty);
    expect(await AuthCapability.refresh(tokens.refreshToken), isNotNull);
  });

  test(
    'revokes the session when a secret several turns old comes back',
    () async {
      final first = await session();
      final second = await AuthCapability.refresh(first.refreshToken);
      final third = await AuthCapability.refresh(second!.refreshToken);
      final fourth = await AuthCapability.refresh(third!.refreshToken);
      expect(await AuthCapability.refresh(first.refreshToken), isNull);
      expect(
        await AuthCapability.refresh(fourth!.refreshToken),
        isNull,
        reason: 'a secret three turns old proves a copy of the session',
      );
    },
  );

  test('keeps the session when a made-up secret names it', () async {
    final tokens = await session();
    expect(
      await AuthCapability.refresh('${tokens.sessionId}.made-up-secret'),
      isNull,
    );
    expect(
      await AuthCapability.refresh(tokens.refreshToken),
      isNotNull,
      reason: 'knowing a session identifier must not close the session',
    );
  });

  test(
    'records where a session was opened, and lists it to its owner',
    () async {
      final tokens = await RequestScope.run(
        RequestScope(
          requestId: Identifier.next(),
          ip: '192.0.2.7',
          userAgent: 'Scribe/1.0 (test)',
        ),
        () => user.signUp.password(
          email: freshEmail(),
          password: 'a good password',
          device: freshDevice(),
        ),
      ).then((result) => (result as SignedIn).session);
      final listed = await user.sessions.of(tokens.accountId);
      expect(
        listed.map((s) => (s.id, s.ip, s.userAgent)),
        [(tokens.sessionId, '192.0.2.7', 'Scribe/1.0 (test)')],
      );
      expect(listed.single.toJson(), isNot(contains('refresh_hash')));
    },
  );

  test('closes one session of its own account only', () async {
    final mine = await session();
    final theirs = await session();
    expect(
      await user.sessions.revoke(mine.accountId, theirs.sessionId),
      isFalse,
    );
    expect(await AuthCapability.refresh(theirs.refreshToken), isNotNull);
    expect(await user.sessions.revoke(mine.accountId, mine.sessionId), isTrue);
    expect(await AuthCapability.refresh(mine.refreshToken), isNull);
    expect(await testRole('other').sessions.of(theirs.accountId), isEmpty);
  });

  test('answers a malformed session identifier as no session', () async {
    final tokens = await session();
    expect(await AuthCapability.refresh('0199.secret'), isNull);
    await AuthCapability.signOut(const SessionId('0199'));
    expect(
      await user.sessions.revoke(tokens.accountId, const SessionId('0199')),
      isFalse,
    );
    expect(
      await user.sessions.revoke(const AccountId('0199'), tokens.sessionId),
      isFalse,
    );
    expect(await user.sessions.of(const AccountId('not an id')), isEmpty);
    expect(
      await AuthCapability.refresh(tokens.refreshToken),
      isNotNull,
      reason: 'a malformed identifier must leave the real session open',
    );
  });
}
