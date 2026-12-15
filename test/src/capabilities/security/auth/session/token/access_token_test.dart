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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/crypto/encoding/base64_url.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/session/token/access_token.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/session/token/session_keys.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

const _secret = 'a-session-secret-of-at-least-32-characters';

const _next = 'the-next-session-secret-of-32-characters';

final _keys = SessionKeys(_secret);

void main() {
  late FixedClock clock;

  setUp(() {
    clock = FixedClock(DateTime.utc(2026, 10, 1, 12));
    Clock.use(clock.now);
  });
  tearDown(Clock.reset);

  AccessToken token() => AccessToken(
    accountId: const AccountId('account-1'),
    role: 'user',
    sessionId: const SessionId('session-1'),
    expiresAt: clock.now().add(const Duration(minutes: 15)),
  );

  test('reads back what it signed', () {
    final read = AccessToken.verify(token().sign(_keys.signing), _keys);
    expect(
      (read?.accountId, read?.role, read?.sessionId),
      ('account-1', 'user', 'session-1'),
    );
  });

  test('refuses a token signed with another secret, or expired', () {
    final text = token().sign(_keys.signing);
    expect(AccessToken.verify(text, SessionKeys('${_secret}x')), isNull);
    clock.advance(const Duration(minutes: 15));
    expect(AccessToken.verify(text, _keys), isNull);
  });

  test('refuses a token whose claims were changed', () {
    final parts = token().sign(_keys.signing).split('.');
    final forged = encodeBase64Url(
      utf8.encode(
        jsonEncode({
          'sub': 'admin',
          'role': 'admin',
          'sid': 's',
          'exp': 9999999999,
        }),
      ),
    );
    expect(
      AccessToken.verify('${parts[0]}.$forged.${parts[2]}', _keys),
      isNull,
    );
  });

  test(
    'refuses a token announcing no algorithm, even with an empty signature',
    () {
      final parts = token().sign(_keys.signing).split('.');
      final none = encodeBase64Url(
        utf8.encode(jsonEncode({'alg': 'none', 'typ': 'JWT'})),
      );
      expect(AccessToken.verify('$none.${parts[1]}.', _keys), isNull);
      expect(AccessToken.verify('garbage', _keys), isNull);
    },
  );

  test('accepts the tokens of the previous secret during a rotation', () {
    final old = token().sign(_keys.signing);
    final rotated = SessionKeys(_next, previous: _secret);
    expect(AccessToken.verify(old, rotated)?.accountId, 'account-1');
    expect(
      AccessToken.verify(token().sign(rotated.signing), rotated),
      isNotNull,
    );
    expect(AccessToken.verify(old, SessionKeys(_next)), isNull);
  });

  test('names its key in its header, and refuses a header changed', () {
    final parts = token().sign(_keys.signing).split('.');
    final header = jsonDecode(utf8.decode(decodeBase64Url(parts[0])));
    expect(header, {'alg': 'HS256', 'typ': 'JWT', 'kid': hasLength(16)});
    final changed = encodeBase64Url(
      utf8.encode(jsonEncode({...header as Map<String, Object?>, 'x': 1})),
    );
    expect(
      AccessToken.verify('$changed.${parts[1]}.${parts[2]}', _keys),
      isNull,
    );
  });
}
