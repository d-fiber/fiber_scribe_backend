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

import 'dart:io';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:test/test.dart';
import '../../../support/clients.dart';

String get _databaseUrl =>
    Platform.environment['DATABASE_TEST_URL'] ?? (throw StateError('DATABASE_TEST_URL is not set'));

const _system = System.trusted('test:postgres');

void main() {
  group('Postgres', () {
    setUpAll(() async {
      Migrations.reset();
      Migrations.register('scribe_test', const [
        Migration(
          'create_scribe_test_notes',
          'CREATE TABLE scribe_test_notes (id text PRIMARY KEY, body text NOT NULL)',
        ),
      ]);
      await Postgres.open(_databaseUrl);
      await Postgres.migrate();
    });

    tearDownAll(() async {
      await Postgres.unscopedSql(_system, 'DELETE FROM scribe_test_notes');
      await Postgres.close();
      Migrations.reset();
    });

    test('opens, migrates, writes and reads back a row', () async {
      await Postgres.unscopedSql(
        _system,
        r'INSERT INTO scribe_test_notes (id, body) VALUES ($1, $2) '
        'ON CONFLICT (id) DO UPDATE SET body = excluded.body',
        ['n1', 'hello'],
      );

      final rows = await Postgres.unscopedSql(
        _system,
        r'SELECT body FROM scribe_test_notes WHERE id = $1',
        ['n1'],
      );

      expect(rows.single.get(const Column<String>('body')), 'hello');
    });

    test(
      'reads many rows of an enum created after the pool opened, as its '
      'labels',
      () async {
        final type = 'scribe_test_mood_${DateTime.now().microsecondsSinceEpoch}';
        await Postgres.unscopedSql(
          _system,
          "CREATE TYPE $type AS ENUM ('calm', 'busy')",
        );
        addTearDown(() => Postgres.unscopedSql(_system, 'DROP TYPE $type'));

        final rows = await Postgres.unscopedSql(
          _system,
          "SELECT 'busy'::$type AS mood, n "
          r'FROM generate_series(1, $1::int) AS n',
          [1000],
        );

        expect(rows, hasLength(1000));
        expect(rows.last.get(const Column<String>('mood')), 'busy');
        expect(rows.last.get(const Column<int>('n')), 1000);
      },
      timeout: const Timeout(Duration(minutes: 1)),
    );

    test('refuses to open a database that does not answer', () async {
      await expectLater(
        Postgres.open(
          'postgres://nobody:x@127.0.0.1:1/none?sslmode=disable',
        ),
        throwsA(anything),
      );
    });
  });
}
