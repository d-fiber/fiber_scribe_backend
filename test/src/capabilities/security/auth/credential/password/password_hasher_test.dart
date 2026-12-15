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

void main() {
  final hasher = PasswordHasher(memoryKib: 256, iterations: 1);

  test('checks a password against its own hash only', () async {
    final hash = await hasher.hash('correct horse battery');
    expect(await hasher.verify('correct horse battery', hash), isTrue);
    expect(await hasher.verify('correct horse batterz', hash), isFalse);
  });

  test('salts each hash, so the same password hashes differently', () async {
    expect(
      await hasher.hash('same password'),
      isNot(await hasher.hash('same password')),
    );
  });

  test('writes the PHC string of Argon2id with its parameters', () async {
    final hash = await PasswordHasher().hash('a long enough password');
    expect(hash, startsWith(r'$argon2id$v=19$m=19456,t=2,p=1$'));
  });

  test('answers false for a malformed or foreign hash', () async {
    for (final encoded in [
      '',
      'plain',
      r'$2b$12$abcdefghijklmnopqrstuuabcdefghijklmnopqrstuvwxyz012',
      r'$argon2i$v=19$m=256,t=1,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2g',
    ]) {
      expect(
        await hasher.verify('anything', encoded),
        isFalse,
        reason: encoded,
      );
    }
  });

  test('asks for a rehash when the parameters changed', () async {
    final hash = await hasher.hash('password one');
    expect(hasher.needsRehash(hash), isFalse);
    expect(PasswordHasher().needsRehash(hash), isTrue);
  });

  test('refuses a hash beyond its queue, as unavailable', () async {
    final busy = PasswordHasher(
      memoryKib: 256,
      iterations: 1,
      concurrency: 1,
      maxWaiting: 2,
    );
    final accepted = [for (var i = 0; i < 3; i++) busy.hash('password $i')];
    await expectLater(
      busy.hash('one too many'),
      throwsA(
        isA<Refusal>()
            .having((r) => r.kind, 'kind', RefusalKind.unavailable)
            .having(
              (r) => r.retryAfter,
              'retryAfter',
              PasswordHasher.busyRetryAfter,
            ),
      ),
    );
    expect(await Future.wait(accepted), hasLength(3));
    expect(await busy.hash('once the queue drained'), isNotEmpty);
  });
}
