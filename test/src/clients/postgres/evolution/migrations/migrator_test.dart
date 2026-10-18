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

import 'package:postgres/postgres.dart' as pg;
import 'package:scribe/scribe.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../../support/clients.dart';

const System _system = System.trusted('tests');

void main() {
  setUp(() async {
    Logger.configure(sink: LogRecorder().call);
    await TestDatabase.open();
  });

  tearDown(() async {
    await TestDatabase.close();
    Migrations.reset();
    Logger.reset();
  });

  test('runs a migration past the time limit of the queries', () async {
    final schema = TestDatabase.schema;
    await Postgres.close();
    final url = Platform.environment['DATABASE_TEST_URL']!;
    final direct = Platform.environment['DATABASE_TEST_DIRECT_URL'];
    await Postgres.open(
      '$url&schema=$schema&query_timeout_ms=300',
      directUrl: direct == null
          ? null
          : '$direct&schema=$schema&query_timeout_ms=300',
    );
    Migrations.register('slow', const [
      Migration('wait', 'SELECT pg_sleep(0.8); CREATE TABLE waited (id int)'),
    ]);
    await Postgres.migrate();
    final rows = await Postgres.unscopedSql(
      _system,
      "SELECT current_setting('statement_timeout') AS limit_ms",
    );
    expect(
      rows.single.get(const Column<String>('limit_ms')),
      '300ms',
      reason: 'the limit comes back for the queries after the migration',
    );
    await expectLater(
      Postgres.unscopedSql(_system, 'SELECT pg_sleep(0.8)'),
      throwsA(anything),
      reason: 'a query still has its limit',
    );
  });

  test('leaves no setting of a migration on a pooled connection', () async {
    final schema = TestDatabase.schema;
    await Postgres.close();
    final url = Platform.environment['DATABASE_TEST_URL']!;
    final direct = Platform.environment['DATABASE_TEST_DIRECT_URL'];
    await Postgres.open(
      '$url&schema=$schema&pool=2',
      directUrl: direct == null ? null : '$direct&schema=$schema&pool=2',
    );
    Migrations.register('settings', const [
      Migration(
        'session_settings',
        "SET search_path TO pg_catalog; SET fiber.scope TO 'system'",
      ),
      Migration.concurrently(
        'session_settings_outside',
        "SET search_path TO pg_catalog; SET fiber.role TO 'admin'",
      ),
      Migration('create_after', 'CREATE TABLE created_after (id int)'),
    ]);
    await Postgres.migrate();
    final sessions = await Future.wait([
      for (var i = 0; i < 2; i++)
        Postgres.plain(
          pg.Sql(
            "SELECT current_setting('search_path'), "
            "coalesce(current_setting('fiber.scope', true), '') "
            "|| coalesce(current_setting('fiber.role', true), ''), "
            "to_regclass('created_after')::text, "
            'pg_sleep(0.2)',
          ),
          const [],
        ),
    ]);
    for (final result in sessions) {
      expect(
        (result.single[0], result.single[1], result.single[2]),
        (schema, '', 'created_after'),
        reason:
            'each connection of the pool has its own settings, none of '
            'the migration',
      );
    }
  });

  test('leaves no lifted time limit on a pooled connection after a failed '
      'migration', () async {
    final schema = TestDatabase.schema;
    await Postgres.close();
    final url = Platform.environment['DATABASE_TEST_URL']!;
    final direct = Platform.environment['DATABASE_TEST_DIRECT_URL'];
    await Postgres.open(
      '$url&schema=$schema&pool=2&query_timeout_ms=300',
      directUrl: direct == null
          ? null
          : '$direct&schema=$schema&pool=2&query_timeout_ms=300',
    );
    Migrations.register('failing', const [
      Migration.concurrently('outside', 'SELECT 1'),
      Migration('broken', 'SELECT 1 / 0'),
    ]);
    await expectLater(Postgres.migrate(), throwsA(anything));
    final sessions = await Future.wait([
      for (var i = 0; i < 2; i++)
        Postgres.plain(
          pg.Sql(
            "SELECT current_setting('statement_timeout'), pg_sleep(0.1)",
          ),
          const [],
        ),
    ]);
    for (final result in sessions) {
      expect(
        result.single[0],
        '300ms',
        reason: 'the connection of the failed run was closed, not pooled',
      );
    }
  });

  test(
    'builds an index concurrently, and drops what a failed build left invalid',
    () async {
      Migrations.register('concurrent', const [
        Migration('create_codes', '''
CREATE TABLE codes (code text NOT NULL);
INSERT INTO codes VALUES ('a'), ('a');
'''),
        Migration.concurrently(
          'index_codes',
          'CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS codes_code ON codes (code)',
        ),
      ]);
      await expectLater(Postgres.migrate(), throwsA(anything));
      Future<List<bool>> validity() async => [
        for (final row in await Postgres.unscopedSql(
          _system,
          'SELECT i.indisvalid AS valid FROM pg_index i '
          "JOIN pg_class c ON c.oid = i.indexrelid WHERE c.relname = 'codes_code'",
        ))
          row.get(const Column<bool>('valid')),
      ];
      expect(await validity(), [false], reason: 'the failed build is left');
      await Postgres.unscopedSql(
        _system,
        'DELETE FROM codes WHERE ctid = (SELECT max(ctid) FROM codes)',
      );
      await Postgres.migrate();
      expect(
        await validity(),
        [true],
        reason: 'the invalid index was dropped, then built again',
      );
    },
  );
}
