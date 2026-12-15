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

import 'package:fiber_scribe_backend/src/capabilities/security/auth/crypto/key/es256_key.dart';
import 'package:test/test.dart';

import '../../support/fake_apple.dart';

const _p384Pem = '''
-----BEGIN PRIVATE KEY-----
MIG2AgEAMBAGByqGSM49AgEGBSuBBAAiBIGeMIGbAgEBBDBMwsF1vZ3vTcO5aT5e
KLqLMIfRX990A4MBcdGTPqFJNXo4U0S26QJIQXX8oR7Hg8uhZANiAAQKg0+ECeqk
LeMa/Bn1IHHEsei3hmG+gcmIsktC6bvKh6OXMP3ys6Zdghny1AOOvMOaAKLPFDMz
HFdyh33irLO04msmd7scKecGx3PJ0fw+hUHEdbtmmkKGa9/k4hlGiBs=
-----END PRIVATE KEY-----
''';

void main() {
  test('signs what the public half of the key verifies', () {
    final key = Es256PrivateKey.fromPem(testP256Pem);
    final message = utf8.encode('header.claims');
    final signature = key.sign(message);
    expect(signature, hasLength(64));
    expect(verifiesWithTestP256(message, signature), isTrue);
    expect(
      verifiesWithTestP256(utf8.encode('header.other'), signature),
      isFalse,
    );
  });

  test('signs the same message the same way, drawing no random k', () {
    final key = Es256PrivateKey.fromPem(testP256Pem);
    expect(key.sign([1, 2, 3]), key.sign([1, 2, 3]));
  });

  test(r'reads a key whose line breaks an environment wrote as \n', () {
    final escaped = testP256Pem.trim().replaceAll('\n', r'\n');
    final message = utf8.encode('a message');
    expect(
      verifiesWithTestP256(
        message,
        Es256PrivateKey.fromPem(escaped).sign(message),
      ),
      isTrue,
    );
  });

  test('refuses what is not a PKCS #8 key on P-256', () {
    for (final pem in [
      '',
      'not a key',
      '-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----',
      _p384Pem,
    ]) {
      expect(
        () => Es256PrivateKey.fromPem(pem),
        throwsFormatException,
        reason: pem,
      );
    }
  });
}
