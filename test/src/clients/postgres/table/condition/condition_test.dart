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
import 'package:fiber_scribe_backend/src/clients/postgres/sql/sql_statement.dart';
import 'package:test/test.dart';

import '../../models/everything.dart';
import '../../models/gen/capabilities/database.dart';

void _expectSql(
  Filter<EverythingWhere> filter,
  String text,
  List<Object?> parameters,
) {
  final where = filter(EverythingWhere());
  final conditions = where.conditions;
  final statement = SqlStatement();
  (conditions.length == 1 ? conditions.single : Conjunction(conditions)).writeTo(statement);
  expect(statement.text, text);
  expect(statement.parameters, parameters);
}

void main() {
  group('Where', () {
    test('puts every value in a parameter, never in the text', () {
      _expectSql(
        (o) => o.name.eq("x'; drop table orders; --"),
        r'"name" = $1',
        ["x'; drop table orders; --"],
      );
    });

    test('joins conditions written in cascade with and', () {
      _expectSql(
        (o) => o.name.eq('paid')..count.gte(10),
        r'("name" = $1 AND "count" >= $2)',
        ['paid', 10],
      );
    });

    test('groups the conditions of any with or', () {
      _expectSql(
        (o) => o.name.eq('paid')..any((o) => o.count.gte(10)..note.isNull()),
        r'("name" = $1 AND ("count" >= $2 OR "note" IS NULL))',
        ['paid', 10],
      );
    });

    test('turns equality with null into IS NULL', () {
      _expectSql((o) => o.note.eq(null), '"note" IS NULL', const []);
      _expectSql((o) => o.note.neq(null), '"note" IS NOT NULL', const []);
    });

    test('sends a value as its column writes it', () {
      _expectSql((o) => o.mood.eq(Mood.busy), r'"mood" = $1', ['busy']);
      _expectSql(
        (o) => o.day.gte(DateTime.utc(2026, 10)),
        r'"day" >= $1',
        ['2026-10-01'],
      );
      _expectSql(
        (o) => o.wait.lt(const Duration(minutes: 90)),
        r'"wait" < $1',
        ['5400.0 seconds'],
      );
    });

    test(
      'sends a list as one array parameter, and matches nothing when empty',
      () {
        _expectSql((o) => o.mood.isIn(Mood.values), r'"mood" = ANY($1)', [
          ['calm', 'busy'],
        ]);
        _expectSql((o) => o.name.isIn(const <String>[]), 'FALSE', const []);
      },
    );

    test('refuses a list longer than the bound, and an empty any', () {
      expect(
        () => _expectSql(
          (o) => o.name.isIn(List.filled(Field.maxInValues + 1, 'x')),
          '',
          const [],
        ),
        throwsArgumentError,
      );
      expect(
        () => _expectSql((o) => o.any((o) => o), '', const []),
        throwsArgumentError,
      );
    });

    test('escapes pattern characters in a prefix', () {
      _expectSql(
        (o) => o.name.startsWith(r'50%_off\'),
        r""""name" LIKE $1 ESCAPE '\'""",
        [r'50\%\_off\\%'],
      );
    });

    test('searches a text anywhere, with or without the case', () {
      _expectSql(
        (o) => o.name.contains('a_b'),
        r""""name" LIKE $1 ESCAPE '\'""",
        [r'%a\_b%'],
      );
      _expectSql(
        (o) => o.note.containsIgnoringCase('Gift'),
        r""""note" ILIKE $1 ESCAPE '\'""",
        ['%Gift%'],
      );
      _expectSql(
        (o) => o.note.startsWith('re'),
        r""""note" LIKE $1 ESCAPE '\'""",
        ['re%'],
      );
    });

    test('negates one condition, or all of a cascade together', () {
      _expectSql(
        (o) => o.not((o) => o.name.eq('x')),
        r'("name" = $1) IS NOT TRUE',
        ['x'],
      );
      _expectSql(
        (o) => o.not((o) => o.name.eq('x')..count.gte(2)),
        r'(("name" = $1 AND "count" >= $2)) IS NOT TRUE',
        ['x', 2],
      );
      expect(
        () => _expectSql((o) => o.not((o) => o), '', const []),
        throwsArgumentError,
      );
    });

    test('refuses a list of array values longer than the bound', () {
      expect(
        () => _expectSql(
          (o) => o.tags.hasAny(List.filled(Field.maxInValues + 1, 'x')),
          '',
          const [],
        ),
        throwsArgumentError,
      );
    });
  });

  test('gives each column the conditions its type allows, and no other', () {
    final o = EverythingWhere();
    final equality = <Object>[o.id, o.flag, o.mood, o.bytes, o.address, o.bits];
    final ordered = <Object>[
      o.count,
      o.ratio,
      o.price,
      o.day,
      o.clock,
      o.at,
      o.wait,
    ];
    final opaque = <Object>[
      o.list,
      o.spot,
      o.home,
    ];
    for (final column in equality) {
      expect(column, isA<Field<EverythingWhere, Object?>>());
      expect(column, isNot(isA<OrderedField<EverythingWhere, Object?>>()));
    }
    for (final column in ordered) {
      expect(column, isA<OrderedField<EverythingWhere, Object?>>());
    }
    expect(o.name, isA<TextField<EverythingWhere, String>>());
    expect(o.note, isA<NullableTextField<EverythingWhere, String>>());
    expect(o.createdAt, isA<OrderedField<EverythingWhere, DateTime>>());
    expect(
      o.createdAt,
      isNot(isA<NullableOrderedField<EverythingWhere, DateTime>>()),
      reason: 'a column with a default refuses null, so it has no isNull',
    );
    expect(o.ownerId, isA<NullableField<EverythingWhere, String>>());
    expect(o.id, isA<Field<EverythingWhere, EverythingId>>());
    for (final column in opaque) {
      expect(column, isA<OpaqueField<EverythingWhere>>());
    }
    expect(o.tags, isA<ArrayField<EverythingWhere, String>>());
    expect(o.payload, isA<JsonField<EverythingWhere, Object?>>());
    expect(o.document, isA<JsonField<EverythingWhere, Object?>>());
    expect(o.moods, isA<ArrayField<EverythingWhere, Mood>>());
  });
}
