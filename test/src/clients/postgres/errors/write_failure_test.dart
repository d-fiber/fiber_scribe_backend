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
import 'package:fiber_scribe_backend/src/clients/postgres/errors/write_failure.dart';
import 'package:test/test.dart';
import '../../../support/clients.dart';

String get _databaseUrl =>
    Platform.environment['DATABASE_TEST_URL'] ?? (throw StateError('DATABASE_TEST_URL is not set'));

const _system = System.trusted('test:write-failure');

Future<WriteResult<List<Row>>> _write(String sql, [List<Object?>? values]) => WriteFailure.capture(
  'scribe_test_failures',
  () => Postgres.unscopedSql(_system, sql, values ?? const []),
);

Matcher _refused(RefusalKind kind, String message) => isA<Rejected<List<Row>>>()
    .having((result) => result.refusal.kind, 'kind', kind)
    .having((result) => result.refusal.message, 'message', message);

void main() {
  setUpAll(() async {
    Migrations.reset();
    Migrations.register('scribe_test_failures', const [
      Migration(
        'create_scribe_test_failures',
        'CREATE TABLE scribe_test_failures (id text PRIMARY KEY, '
            'small smallint, '
            'size integer CHECK (size > 0), '
            'parent text REFERENCES scribe_test_failures (id))',
      ),
      Migration(
        'create_scribe_test_locked',
        'CREATE TABLE scribe_test_locked (id text PRIMARY KEY); '
            'REVOKE INSERT ON scribe_test_locked FROM CURRENT_USER',
      ),
    ]);
    await Postgres.open(_databaseUrl);
    await Postgres.migrate();
  });

  tearDownAll(() async {
    await Postgres.unscopedSql(_system, 'DELETE FROM scribe_test_failures');
    await Postgres.close();
    Migrations.reset();
  });

  test('turns a duplicate key into a conflict that names no column', () async {
    await _write(
      r'INSERT INTO scribe_test_failures (id) VALUES ($1) ON CONFLICT DO NOTHING',
      ['twice'],
    );

    expect(
      await _write(r'INSERT INTO scribe_test_failures (id) VALUES ($1)', [
        'twice',
      ]),
      _refused(
        RefusalKind.conflict,
        'a row with the same unique values already exists',
      ),
    );
  });

  test(
    'tells a missing reference, a missing value and a broken rule apart',
    () async {
      expect(
        await _write(
          "INSERT INTO scribe_test_failures (id, parent) VALUES ('child', 'none')",
        ),
        _refused(
          RefusalKind.conflict,
          'a row it refers to does not exist, or is still referred to',
        ),
      );
      expect(
        await _write('INSERT INTO scribe_test_failures (id) VALUES (NULL)'),
        _refused(RefusalKind.conflict, 'a required value is missing'),
      );
      expect(
        await _write(
          "INSERT INTO scribe_test_failures (id, size) VALUES ('ruled', 0)",
        ),
        _refused(RefusalKind.conflict, 'a value breaks a rule of the table'),
      );
    },
  );

  test(
    'turns a number too large for its column into an invalid value',
    () async {
      expect(
        await _write(
          "INSERT INTO scribe_test_failures (id, small) VALUES ('big', 70000)",
        ),
        _refused(
          RefusalKind.invalid,
          'a value falls outside the range of its column',
        ),
      );
    },
  );

  test('turns a refused privilege into a denial', () async {
    expect(
      await _write("INSERT INTO scribe_test_locked (id) VALUES ('x')"),
      _refused(
        RefusalKind.denied,
        'the row belongs to a group the caller is not in',
      ),
    );
  });

  test('turns a statement cancelled past its timeout into unavailable', () async {
    expect(
      await _write(
        r"DO $$ BEGIN RAISE EXCEPTION 'cancelled' USING ERRCODE = '57014'; END $$",
      ),
      _refused(RefusalKind.unavailable, 'the database did not answer'),
    );
  });
}
