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

const System _system = System.trusted('test:database-capability');

void main() {
  setUp(TestDatabase.open);
  tearDown(TestDatabase.close);

  test('runs a body in a transaction, rolled back when it throws', () async {
    await DatabaseCapability.unscopedSql(
      _system,
      'CREATE TABLE notes (body text NOT NULL)',
    );
    await DatabaseCapability.transaction(() async {
      expect(DatabaseCapability.inTransaction, isTrue);
      await DatabaseCapability.unscopedSql(
        _system,
        r'INSERT INTO notes VALUES ($1)',
        ['kept'],
      );
    });
    await expectLater(
      DatabaseCapability.transaction(() async {
        await DatabaseCapability.unscopedSql(
          _system,
          r'INSERT INTO notes VALUES ($1)',
          ['dropped'],
        );
        throw StateError('rolled back');
      }),
      throwsStateError,
    );
    final rows = await DatabaseCapability.unscopedSql(
      _system,
      'SELECT body FROM notes',
    );
    expect(
      [for (final row in rows) row.get(const Column<String>('body'))],
      [
        'kept',
      ],
    );
    expect(DatabaseCapability.inTransaction, isFalse);
  });

  test('answers no difference for no table', () async {
    expect(await DatabaseCapability.differences(const []), isEmpty);
  });
}
