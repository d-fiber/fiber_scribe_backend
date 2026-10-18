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
import 'package:test/test.dart';

import '../models/gen/capabilities/database.dart';
import '../support/shop_database.dart';

void main() {
  useShopDatabase();

  group('json', () {
    test(
      'reads a date, a jsonb map and a null back as Postgres stores them',
      () async {
        final placed = DateTime.utc(2026, 9, 30, 8, 15);
        final stored = await asCaller(account(alice), () async {
          return ok(
            await orderTable.insert(
              OrderDraft(
                id: OrderId(Identifier.next()),
                status: 'new',
                total: 3,
                extra: const {
                  'gift': true,
                  'lines': [1, 2],
                },
                createdAt: placed,
              ),
            ),
          );
        });
        expect(stored.createdAt, placed);
        expect(stored.extra, {
          'gift': true,
          'lines': [1, 2],
        });
        expect(stored.note, isNull);
      },
    );

    test('a column the JSON leaves out takes its default', () async {
      final stored = await asCaller(
        account(alice),
        () async => ok(await orderTable.insert(orderDraft())),
      );
      expect(
        DateTime.now().toUtc().difference(stored.createdAt).inMinutes,
        lessThan(1),
      );
    });

    test('an update casts a date and filters on one', () async {
      await asCaller(account(alice), () async {
        final mine = ok(await orderTable.insert(orderDraft()));
        final later = DateTime.utc(2030);
        ok(
          await orderTable
              .where((o) => o.id.eq(mine.id))
              .update((o) => o.createdAt(later)..note('moved')),
        );
        final found = await orderTable
            .where((o) => o.createdAt.gte(DateTime.utc(2029)))
            .one();
        expect((found?.createdAt, found?.note), (later, 'moved'));
      });
    });

    test('an upsert sets a column back to null', () async {
      await asCaller(account(alice), () async {
        final mine = ok(
          await orderTable.insert(
            OrderDraft(
              id: OrderId(Identifier.next()),
              status: 'new',
              total: 1,
              note: 'x',
            ),
          ),
        );
        final replaced = ok(
          await orderTable.upsert(
            OrderDraft(id: mine.id, status: 'new', total: 1),
          ),
        );
        expect(replaced.note, isNull);
      });
    });

    test(
      'refuses an empty where, and an update that sets nothing',
      () {
        expect(() => noteTable.where((o) => o), throwsArgumentError);
        expect(
          () => noteTable
              .where((o) => o.id.eq(const NoteId('x')))
              .update((o) => o),
          throwsArgumentError,
        );
      },
    );
  });
}
