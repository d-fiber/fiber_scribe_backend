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
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:fiber_scribe_backend/src/capabilities/security/auth/crypto/digests.dart';
import 'package:test/test.dart';

/// A random text of up to [max] characters, from ASCII to emoji.
String randomText(Random random, int max) {
  const alphabet = ['a', 'Z', '0', '.', '-', 'é', '€', '漢', '😀', '\n'];
  return List<String>.generate(random.nextInt(max + 1), (_) => alphabet[random.nextInt(alphabet.length)]).join();
}

void main() {
  test('hashes the NIST vectors as before', () {
    // Arrange
    const texts = ['', 'abc', 'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'];

    // Act
    final digests = [for (final text in texts) sha256Hex(text)];

    // Assert
    expect(digests, [
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    ]);
  });

  test('keeps the digests package:crypto gave on random secrets', () {
    // Arrange
    final random = Random(20261214);
    final secrets = [for (var at = 0; at < 2000; at++) randomText(random, 120)];
    final keys = [for (var at = 0; at < 2000; at++) randomText(random, 90)];

    // Act
    final mismatches = [
      for (var at = 0; at < secrets.length; at++)
        if (sha256Hex(secrets[at]) != crypto.sha256.convert(utf8.encode(secrets[at])).toString() ||
            hmacHex(keys[at], secrets[at]) !=
                crypto.Hmac(crypto.sha256, utf8.encode(keys[at])).convert(utf8.encode(secrets[at])).toString())
          at,
    ];

    // Assert
    expect(mismatches, isEmpty);
  });
}
