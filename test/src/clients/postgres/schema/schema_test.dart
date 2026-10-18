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
import 'dart:io';
import 'dart:typed_data';

import 'package:scribe/scribe.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../models/everything.dart';
import '../models/gen/capabilities/database.dart';

const EverythingId _id = EverythingId(
  '01a0f000-0000-7000-8000-000000000001',
);
const CustomerId _owner = CustomerId('01a0f000-0000-7000-8000-0000000000aa');

const int _pastDoublePrecision = (1 << 53) + 1;

EverythingDraft _sample() => EverythingDraft(
  id: _id,
  ownerId: _owner,
  flag: true,
  name: 'Ada',
  code: 'abc',
  small: 7,
  count: 3,
  big: _pastDoublePrecision,
  ratio: 0.5,
  precise: double.nan,
  price: Decimal.parse('1234567890123456.1234'),
  bytes: Uint8List.fromList([0, 1, 254, 255]),
  bits: '1011',
  day: DateTime.utc(2026, 10),
  clock: const Duration(hours: 10, minutes: 30, milliseconds: 500),
  clockZoned: const Duration(hours: 8, minutes: 15),
  at: DateTime.utc(2026, 10, 1, 9, 30, 15, 123),
  naive: DateTime.utc(2026, 10, 1, 9),
  wait: const Duration(days: 1, hours: 2, seconds: 3),
  address: InternetAddress('192.168.0.1'),
  network: PgCidr.parse('10.0.0.0/8'),
  card: MacAddress.parse('08-00-2B-01-02-03'),
  payload: const {
    'gift': true,
    'lines': [1, 2],
  },
  list: const [1, 'two', null],
  document: const Address(street: 'Main', zip: '75001'),
  spot: const PgPoint(1.5, -2),
  span: const PgRange(1, 10, upperInclusive: true),
  window: PgRange(DateTime.utc(2026, 10, 1, 9, 0, 0, 500), null),
  days: PgRange(DateTime.utc(2026, 10), DateTime.utc(2026, 10, 5)),
  mood: Mood.busy,
  home: const Address(street: 'Elm'),
  tags: const ['a', 'b'],
  moods: const [Mood.calm, Mood.busy],
  secret: 'hunter2',
);

Future<List<Row>> _sql(String text) => Postgres.unscopedSql(_system, text);

const System _system = System.trusted('tests');

void main() {
  setUp(() async {
    Logger.configure(sink: LogRecorder().call);
    await TestDatabase.open();
    Migrations.register('test', [
      Migration('create_customers', customerTable.schema.createSql),
      Migration('create_everything', everythingTable.schema.createSql),
    ]);
    await Postgres.migrate();
    await customerTable.insert(const CustomerDraft(id: _owner));
  });
  tearDown(() async {
    await TestDatabase.close();
    Migrations.reset();
    Logger.reset();
  });

  test('creates a table that the schema check finds conforming', () async {
    await Postgres.verify([everythingTable.schema]);
  });

  test('writes and reads back every type as it was', () async {
    final stored = switch (await everythingTable
        .unscoped(_system)
        .insert(_sample())) {
      Written(:final value) => value,
      Rejected(:final refusal) => throw refusal,
    };
    final read = (await everythingTable.unscoped(_system).find(_id))!;
    for (final row in [stored, read]) {
      expect(row.toJson(), {
        ...everythingTable.write(_sample())..remove('secret'),
        'span': row.toJson()['span'],
        'number': row.number,
        'created_at': row.toJson()['created_at'],
      });
    }
    expect(
      read.span,
      const PgRange(1, 11),
      reason: 'Postgres keeps a range of integers as [lower,upper)',
    );
    expect(read.window, PgRange(DateTime.utc(2026, 10, 1, 9, 0, 0, 500), null));
    expect(
      read.days,
      PgRange(DateTime.utc(2026, 10), DateTime.utc(2026, 10, 5)),
    );
    expect(read.precise.isNaN, isTrue);
    expect(
      read.price,
      Decimal.parse('1234567890123456.1234'),
      reason: 'numeric keeps digits',
    );
    expect(
      await everythingTable.unscoped(_system).all.sumDecimal((o) => o.price),
      Decimal.parse('1234567890123456.1234'),
      reason: 'a sum of numeric is exact',
    );
    expect(
      await everythingTable
          .unscoped(_system)
          .where((o) => o.id.eq(_id))
          .update((o) => o.price(Decimal.parse('0.00001'))),
      isA<Rejected<int>>(),
      reason: 'a numeric(20, 4) holds four digits after the point',
    );
    expect(read.big, _pastDoublePrecision, reason: 'bigint keeps digits');
    expect(read.number, isPositive, reason: 'the bigserial is numbered');
    expect(
      DateTime.now().toUtc().difference(read.createdAt).inMinutes,
      lessThan(1),
      reason: 'a null field with a default takes it',
    );
    expect(read.secret, 'hunter2', reason: 'a secret is written and read');
    expect(read.toJson(), isNot(contains('secret')));
    expect(Everything.fromJson(read.toJson()).secret, isNull);
  });

  test(
    'filters and updates on typed columns as their columns write them',
    () async {
      final table = everythingTable.unscoped(_system);
      await table.insert(_sample());
      final found = await table
          .where(
            (o) => o.mood.eq(Mood.busy)
              ..day.gte(DateTime.utc(2026, 9, 30))
              ..wait.lt(const Duration(days: 2))
              ..bytes.eq(Uint8List.fromList([0, 1, 254, 255]))
              ..at.lt(DateTime.utc(2027))
              ..clock.gt(const Duration(hours: 10))
              ..tags.hasAny(['z', 'b'])
              ..tags.hasAll(['a', 'b'])
              ..moods.hasAll([Mood.calm])
              ..tags.eq(['a', 'b'])
              ..span.eq(const PgRange(1, 11))
              ..days.eq(
                PgRange(DateTime.utc(2026, 10), DateTime.utc(2026, 10, 5)),
              )
              ..any((o) => o.note.isNull()..name.eq('nobody')),
          )
          .one();
      expect(found?.id, _id);
      expect(await table.all.sum((o) => o.ratio), 0.5);
      expect(await table.where((o) => o.tags.hasAny(['z'])).count(), 0);
      expect(
        await table.all.select((r) => r.value((o) => o.moods)),
        [
          [Mood.calm, Mood.busy],
        ],
      );
      final changed = await table
          .where((o) => o.id.eq(_id))
          .update(
            (o) => o.mood(Mood.calm)
              ..wait(const Duration(minutes: 5))
              ..day(DateTime.utc(2030, 1, 2))
              ..price(Decimal.parse('0.0001'))
              ..note('moved'),
          );
      expect((changed as Written<int>).value, 1);
      final read = (await table.find(_id))!;
      expect(
        (read.mood, read.wait, read.day, read.price, read.note),
        (
          Mood.calm,
          const Duration(minutes: 5),
          DateTime.utc(2030, 1, 2),
          Decimal.parse('0.0001'),
          'moved',
        ),
      );
      final sorted = await table.all
          .order((o) => o.createdAt, descending: true)
          .get();
      expect(sorted, hasLength(1));
    },
  );

  test('sums each kind of number with the type of its column', () async {
    final table = everythingTable.unscoped(_system);
    Future<List<(double, int, Decimal)>> sums() => table.all.select(
      (r) => (
        r.sum((o) => o.ratio),
        r.sum((o) => o.big),
        r.sumDecimal((o) => o.price),
      ),
    );
    expect(await sums(), [(0.0, 0, Decimal.zero)], reason: 'no row');
    expect(await table.all.sum((o) => o.big), 0);
    await table.insert(_sample());
    expect(await sums(), [
      (0.5, _pastDoublePrecision, Decimal.parse('1234567890123456.1234')),
    ]);
    expect(await table.all.sum((o) => o.ratio), 0.5);
    final grouped = table.all.groupBy((o) => o.mood);
    Future<List<int>> counted(void Function(Having<EverythingWhere> h) by) =>
        grouped.having(by).select((g) => g.count());
    expect(
      await counted((h) => h.sumDecimal((o) => o.price).gt(Decimal.one)),
      [1],
    );
    expect(
      await counted(
        (h) => h.sumDecimal((o) => o.price).lt(Decimal.parse('0.5')),
      ),
      isEmpty,
    );
    expect(await counted((h) => h.sum((o) => o.ratio).gte(0.5)), [1]);
    expect(
      await grouped.select(
        (g) => (g.value((o) => o.mood), g.sumDecimal((o) => o.price)),
      ),
      [(Mood.busy, Decimal.parse('1234567890123456.1234'))],
    );
  });

  test('names each difference between the model and the database', () async {
    await _sql('ALTER TABLE everything DROP COLUMN note');
    await _sql('ALTER TABLE everything ALTER COLUMN name TYPE varchar(5)');
    await _sql('ALTER TABLE everything ALTER COLUMN flag DROP NOT NULL');
    await _sql('ALTER TABLE everything ADD COLUMN stray text NOT NULL');
    await _sql('DROP TYPE mood CASCADE');
    await _sql("CREATE TYPE mood AS ENUM ('calm')");
    await expectLater(
      Postgres.verify([everythingTable.schema]),
      throwsA(
        isA<SchemaMismatchError>().having(
          (error) => error.message,
          'message',
          allOf([
            contains('ALTER TABLE "everything" ADD COLUMN "note" text;'),
            contains('everything.name is character varying(5)'),
            contains('ALTER COLUMN "flag" SET NOT NULL'),
            contains('everything.stray refuses null without a default'),
            contains("ALTER TYPE \"mood\" ADD VALUE 'busy';"),
            contains('everything.mood does not exist'),
          ]),
        ),
      ),
    );
  });

  test('names a rule of the model that the database lacks', () async {
    await _sql('ALTER TABLE everything DROP CONSTRAINT everything_name_key');
    await _sql(
      'ALTER TABLE everything ALTER COLUMN name TYPE text COLLATE "default"',
    );
    await _sql('ALTER TABLE everything ALTER COLUMN created_at DROP DEFAULT');
    await _sql('ALTER TABLE everything DROP CONSTRAINT everything_count_check');
    await expectLater(
      Postgres.verify([everythingTable.schema]),
      throwsA(
        isA<SchemaMismatchError>().having(
          (error) => error.message,
          'message',
          allOf([
            contains('ALTER TABLE "everything" ADD UNIQUE ("name");'),
            contains(
              'everything.name sorts by the default collation, the model says C',
            ),
            contains('ALTER COLUMN "created_at" SET DEFAULT now();'),
            contains('ALTER TABLE "everything" ADD CHECK ((count >= 0));'),
          ]),
        ),
      ),
    );
  });

  test(
    'takes a unique index on values that are not null, and ignores a rule '
    'the model does not declare',
    () async {
      await _sql('ALTER TABLE everything DROP CONSTRAINT everything_name_key');
      await _sql(
        'CREATE UNIQUE INDEX everything_name ON everything (name) '
        'WHERE name IS NOT NULL',
      );
      await _sql('ALTER TABLE everything ADD CHECK (small > -100)');
      await Postgres.verify([everythingTable.schema]);
    },
  );

  test('gives the statements that create a missing table', () async {
    await _sql('DROP TABLE everything');
    await expectLater(
      Postgres.verify([everythingTable.schema]),
      throwsA(
        isA<SchemaMismatchError>().having(
          (error) => error.message,
          'message',
          contains('CREATE TABLE "everything" ('),
        ),
      ),
    );
  });

  test('reads back a GenModel from the JSON it writes', () {
    final receipt = Receipt(
      id: 'r1',
      total: 42,
      at: DateTime.utc(2026, 10, 1, 8),
      wait: const Duration(minutes: 3),
      mood: Mood.busy,
      moods: const [Mood.calm],
      bytes: Uint8List.fromList([1, 2]),
      address: const Address(street: 'Main'),
      extra: const {'a': 1},
    );
    final json =
        jsonDecode(jsonEncode(receipt.toJson())) as Map<String, Object?>;
    expect(Receipt.fromJson(json).toJson(), receipt.toJson());
    expect(json['at'], '2026-10-01T08:00:00.000Z');
    expect(json['mood'], 'busy');
  });
}
