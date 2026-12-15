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

import '../../../../support/clients.dart';
import '../support/environment.dart';
import '../support/jobs.dart';

const String _first = 'env-a-';
const String _second = 'env-b-';

Future<void> _clearValkey() async {
  for (final pattern in ['*q:unique:*', '*q:delayed*']) {
    final keys = await Valkey.client.command(['KEYS', pattern]);
    for (final key in (keys as List<Object?>?) ?? const <Object?>[]) {
      await Valkey.client.command(['DEL', '$key']);
    }
  }
}

void main() {
  final handled = <String>[];

  Future<QueueClientBuilder<Note>> open(
    String prefix, {
    Duration? unique,
  }) async {
    await QueueCapability.reset();
    final queue = textQueue(
      'prefixed-notes',
      (message) async => handled.add(message.data.text),
    );
    if (unique != null) queue.unique((job) => job.text, within: unique);
    await QueueCapability.openWith(
      MemoryBroker(),
      queues: [queue],
      prefix: prefix,
    );
    return queue;
  }

  setUp(() async {
    handled.clear();
    Models.register<Note>(Note.fromJson);
    await Valkey.open(valkeyTestUrl());
    await _clearValkey();
  });
  tearDown(() async {
    await QueueCapability.reset();
    await _clearValkey();
    await Valkey.close();
    Migrations.reset();
  });

  test('leaves a due delayed job to the queues of its own prefix', () async {
    final first = await open(_first);
    await first.push(
      const Note('first environment'),
      delay: const Duration(milliseconds: 20),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await open(_second);
    expect(await QueueCapability.drain(), 0);
    expect(
      handled,
      isEmpty,
      reason: 'the second prefix published a job of the first',
    );
    await open(_first);
    expect(await QueueCapability.drain(), 1);
    expect(handled, ['first environment']);
  });

  test('keeps the unique keys of two prefixes apart', () async {
    const within = Duration(minutes: 1);
    final first = await open(_first, unique: within);
    await first.push(const Note('account 1'));
    expect(await QueueCapability.drain(), 1);
    final second = await open(_second, unique: within);
    await second.push(const Note('account 1'));
    expect(
      await QueueCapability.drain(),
      1,
      reason: 'the second prefix found the key of the first taken',
    );
    expect(handled, ['account 1', 'account 1']);
  });
}
