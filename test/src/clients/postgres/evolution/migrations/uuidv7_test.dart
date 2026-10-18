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

import 'package:scribe/scribe.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../../support/clients.dart';

const System _system = System.trusted('tests');

const ColumnSchema _key = ColumnSchema(
  name: 'id',
  sqlType: 'uuid',
  catalogType: 'uuid',
  notNull: true,
  primary: true,
  defaultSql: 'scribe_uuidv7()',
);

const ColumnSchema _position = ColumnSchema(
  name: 'position',
  sqlType: 'integer',
  catalogType: 'integer',
  notNull: true,
);

const TableSchema _stamped = TableSchema('stamped', [_key, _position]);

const String _moveToVersion7 =
    'ALTER TABLE "stamped" ALTER COLUMN "id" SET DEFAULT scribe_uuidv7();';

Future<List<Row>> _sql(String text, [List<Object?> parameters = const []]) =>
    Postgres.unscopedSql(_system, text, parameters);

Future<List<String>> _keysByPosition() async => [
  for (final row in await _sql(
    'SELECT id::text AS id FROM stamped ORDER BY position',
  ))
    row.get(const Column<String>('id')),
];

void main() {
  late LogRecorder recorder;

  setUp(() async {
    recorder = LogRecorder();
    Logger.configure(sink: recorder.call);
    await TestDatabase.open();
  });
  tearDown(() async {
    await TestDatabase.close();
    Migrations.reset();
    Logger.reset();
  });

  group('scribe_uuidv7', () {
    test('gives a row inserted without its key a UUID version 7, in the '
        'order of the inserts', () async {
      Migrations.register('test', [
        Migration('create_stamped', _stamped.createSql),
      ]);
      await Postgres.migrate();
      await Postgres.verify(const [_stamped]);
      final before = DateTime.now().toUtc();

      for (var position = 0; position < 5; position++) {
        await _sql(
          r'INSERT INTO stamped (position) VALUES ($1::integer)',
          [position],
        );
        await Future<void>.delayed(const Duration(milliseconds: 3));
      }

      final keys = await _keysByPosition();
      expect(keys, everyElement(predicate(Identifier.isValid, 'a UUID v7')));
      expect([...keys]..sort(), keys, reason: 'a later insert sorts later');
      for (final key in keys) {
        expect(
          Identifier.timeOf(key).difference(before).inSeconds.abs(),
          lessThan(60),
          reason: 'the key carries the time of its insert',
        );
      }
    });

    test('draws a distinct key for each row of one statement', () async {
      await Postgres.migrate();

      final rows = await _sql(
        'SELECT count(DISTINCT scribe_uuidv7()) AS n '
        'FROM generate_series(1, 1000)',
      );

      expect(rows.single.get(const Column<int>('n')), 1000);
    });

    test('is created again for a database migrated before it', () async {
      await Postgres.migrate();
      await _sql('DROP FUNCTION scribe_uuidv7()');
      await _sql(
        "DELETE FROM __migrations__ WHERE owner = 'database' AND "
        "name = 'create_uuidv7'",
      );

      await Postgres.migrate();

      final rows = await _sql('SELECT scribe_uuidv7()::text AS id');
      expect(
        Identifier.isValid(rows.single.get(const Column<String>('id'))),
        isTrue,
      );
    });
  });

  group('the schema check', () {
    test('accepts a key that defaults to gen_random_uuid(), with a warning '
        'that gives the statement moving it to scribe_uuidv7()', () async {
      Migrations.register('test', const [
        Migration(
          'create_stamped',
          'CREATE TABLE stamped (id uuid PRIMARY KEY '
              'DEFAULT gen_random_uuid(), position integer NOT NULL)',
        ),
      ]);
      await Postgres.migrate();

      await Postgres.verify(const [_stamped]);

      expect(
        [
          for (final entry in recorder.entries)
            if (entry['scope'] == 'database:verify') entry['sql'],
        ],
        [_moveToVersion7],
      );
    });

    test('names a key without a default where the model says '
        'scribe_uuidv7()', () async {
      Migrations.register('test', const [
        Migration(
          'create_stamped',
          'CREATE TABLE stamped (id uuid PRIMARY KEY, '
              'position integer NOT NULL)',
        ),
      ]);
      await Postgres.migrate();

      await expectLater(
        Postgres.verify(const [_stamped]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            contains('ALTER COLUMN "id" SET DEFAULT scribe_uuidv7();'),
          ),
        ),
      );
    });
  });
}
