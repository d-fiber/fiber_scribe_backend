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

import 'package:fiber_scribe_backend/src/capabilities/security/auth/credential/mfa/recovery_codes.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/credential/mfa/totp.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/crypto/encoding/base32.dart';
import 'package:fiber_scribe_backend/src/capabilities/security/auth/crypto/sealed_box.dart';
import 'package:test/test.dart';

final _rfcSecret = utf8.encode('12345678901234567890');

void main() {
  test(
    'gives the codes of the test vectors of RFC 6238, cut to six digits',
    () {
      for (final (seconds, code) in [
        (59, '287082'),
        (1111111109, '081804'),
        (1111111111, '050471'),
        (1234567890, '005924'),
        (2000000000, '279037'),
      ]) {
        expect(
          Totp.codeAt(_rfcSecret, seconds ~/ 30),
          code,
          reason: 'T = $seconds',
        );
      }
    },
  );

  test('accepts the step before and after, and nothing further', () {
    final now = DateTime.utc(2026, 10, 11, 12);
    final step = Totp.stepAt(now);
    for (final offset in [-1, 0, 1]) {
      expect(
        Totp.matchingStep(
          _rfcSecret,
          Totp.codeAt(_rfcSecret, step + offset),
          now,
        ),
        step + offset,
      );
    }
    expect(
      Totp.matchingStep(_rfcSecret, Totp.codeAt(_rfcSecret, step + 2), now),
      isNull,
    );
    expect(Totp.matchingStep(_rfcSecret, '12345', now), isNull);
  });

  test('writes base32 as RFC 4648 does, without padding', () {
    for (final (plain, encoded) in [
      ('', ''),
      ('f', 'MY'),
      ('fo', 'MZXQ'),
      ('foo', 'MZXW6'),
      ('foob', 'MZXW6YQ'),
      ('fooba', 'MZXW6YTB'),
      ('foobar', 'MZXW6YTBOI'),
    ]) {
      expect(encodeBase32(utf8.encode(plain)), encoded, reason: plain);
    }
  });

  test('builds the address an authenticator app reads', () {
    final uri = Totp.uri(_rfcSecret, issuer: 'Fiber', label: 'ada@example.com');
    expect(uri.scheme, 'otpauth');
    expect(uri.host, 'totp');
    expect(Uri.decodeComponent(uri.path), '/Fiber:ada@example.com');
    expect(uri.queryParameters, {
      'secret': encodeBase32(_rfcSecret),
      'issuer': 'Fiber',
      'algorithm': 'SHA1',
      'digits': '6',
      'period': '30',
    });
  });

  test('opens a sealed secret only for its own context and key', () {
    final box = SealedBox(
      'a-token-secret-of-at-least-32-characters!!',
      'totp v1',
    );
    final sealed = box.seal(_rfcSecret, 'account:1');
    expect(box.open(sealed, 'account:1'), _rfcSecret);
    expect(box.open(sealed, 'account:2'), isNull);
    expect(
      SealedBox(
        'another-token-secret-of-32-characters!!!',
        'totp v1',
      ).open(sealed, 'account:1'),
      isNull,
    );
    final bytes = base64Url.decode(sealed)..[20] ^= 1;
    expect(box.open(base64Url.encode(bytes), 'account:1'), isNull);
    expect(box.open('not base64 at all', 'account:1'), isNull);
    expect(box.seal(_rfcSecret, 'account:1'), isNot(sealed));
  });

  test('draws ten recovery codes, and reads one however it is typed', () {
    final codes = RecoveryCodes.draw();
    expect(codes, hasLength(10));
    expect(codes.toSet(), hasLength(10));
    expect(codes.first, matches(RegExp(r'^[A-Z2-7]{5}-[A-Z2-7]{5}$')));
    expect(RecoveryCodes.normalize(' k7qxm 2pzra '), 'K7QXM2PZRA');
    expect(RecoveryCodes.normalize('K7QXM-2PZR1'), isNull);
  });
}
