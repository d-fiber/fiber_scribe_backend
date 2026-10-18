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

import 'package:scribe/src/process/logging/redaction.dart';
import 'package:test/test.dart';

void main() {
  group('Redaction.isSensitiveKey', () {
    const sensitive = [
      'password',
      'X-Api-Key',
      'apiKey',
      'client_secret',
      'refresh_token',
      'Set-Cookie',
      'passphrase',
      'pwd',
      'id_jwt',
      'sessionId',
      'csrf',
      'key',
      'sig',
      'otp',
      'pin',
      'auth',
    ];
    const plain = ['account_id', 'queue', 'code', 'cache_key_count', 'author'];

    for (final name in sensitive) {
      test('masks a field named $name', () {
        expect(Redaction.isSensitiveKey(name), isTrue, reason: name);
      });
    }
    for (final name in plain) {
      test('keeps a field named $name', () {
        expect(Redaction.isSensitiveKey(name), isFalse, reason: name);
      });
    }
  });

  group('Redaction.redactText', () {
    const cases = {
      'postgres://app:hunter2@db/x': 'postgres://[redacted]@db/x',
      'GET /x?token=abc&page=2': 'GET /x?token=[redacted]&page=2',
      'Authorization: Bearer abc.def': 'Authorization: [redacted]',
      'authorization: bearer abc.def': 'authorization: [redacted]',
      'sent with Bearer abc.def, refused':
          'sent with Bearer [redacted], refused',
      'protocols scribe, bearer.abc.def': 'protocols scribe, bearer [redacted]',
      'next=https://app.example/cb?token=abc&state=1':
          'next=https://app.example/cb?token=[redacted]&state=1',
      'bad body {"password":"hunter2","name":"ada"}':
          'bad body {"password":[redacted],"name":"ada"}',
      "{'token': 'a b c', 'page': 2}": "{'token': [redacted], 'page': 2}",
      '{password: hunter2, user: ada}': '{password: [redacted], user: ada}',
      'x-api-key: abc123': 'x-api-key: [redacted]',
      'password=a=b&page=2': 'password=[redacted]&page=2',
      'StateError: the broker did not answer in time':
          'StateError: the broker did not answer in time',
      'retry at 12:00, page=2': 'retry at 12:00, page=2',
      'see https://example.com/a@b': 'see https://example.com/a@b',
      '': '',
    };
    for (final MapEntry(key: text, value: expected) in cases.entries) {
      test('turns "$text" into "$expected"', () {
        expect(Redaction.redactText(text), expected);
      });
    }

    test('reads a long run of separators in linear time', () {
      final text = 'token${'=:' * 100000}';
      final watch = Stopwatch()..start();
      Redaction.redactText(text);

      expect(watch.elapsedMilliseconds, lessThan(500));
    });
  });

  group('Redaction.redact', () {
    test('masks nested secrets and the credentials quoted in a text', () {
      expect(
        Redaction.redact({
          'password': 'x',
          'nested': {
            'apiKey': 'y',
            'items': ['token=z', 1],
          },
          'reason': 'connect to valkey://:pw@cache failed',
        }),
        {
          'password': '[redacted]',
          'nested': {
            'apiKey': '[redacted]',
            'items': ['token=[redacted]', 1],
          },
          'reason': 'connect to valkey://[redacted]@cache failed',
        },
      );
    });
  });
}
