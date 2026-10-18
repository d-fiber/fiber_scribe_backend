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

import 'dart:async';

import 'dart:convert';

import 'package:scribe/scribe.dart';
import 'package:test/test.dart';

import '../models/gen/capabilities/database.dart';
import '../support/shop_database.dart';

void main() {
  useShopDatabase();

  group('reads', () {
    test(
      'refuses a text holding NUL in a condition, naming no value',
      () async {
        ok(await noteTable.insert(noteDraft('plain')));
        final invalidWithoutValue = isA<Refusal>()
            .having((refusal) => refusal.kind, 'kind', RefusalKind.invalid)
            .having(
              (refusal) => refusal.message,
              'message',
              isNot(contains('secret')),
            );
        await expectLater(
          noteTable.where((o) => o.body.eq('secret\u0000')).get(),
          throwsA(invalidWithoutValue),
          reason: 'an equality on a text column',
        );
        await expectLater(
          noteTable
              .where((o) => o.body.isIn(['plain', 'secret\u0000']))
              .count(),
          throwsA(invalidWithoutValue),
          reason: 'a list of texts',
        );
        expect(
          await noteTable.where((o) => o.body.eq('plain')).count(),
          1,
          reason: 'a text without NUL reads as before',
        );
      },
    );

    test(
      'refuses a key its column cannot read as invalid, naming no value',
      () async {
        final invalidWithoutValue = isA<Refusal>()
            .having((refusal) => refusal.kind, 'kind', RefusalKind.invalid)
            .having(
              (refusal) => refusal.message,
              'message',
              isNot(contains('not-a-uuid')),
            );
        await expectLater(
          noteTable.find(const NoteId('not-a-uuid')),
          throwsA(invalidWithoutValue),
          reason: 'a find on a table without row-level security',
        );
        await asCaller(account(alice), () async {
          await expectLater(
            orderTable.find(const OrderId('not-a-uuid')),
            throwsA(invalidWithoutValue),
            reason: 'a find under row-level security',
          );
          await expectLater(
            orderTable
                .where((o) => o.id.isIn([const OrderId('not-a-uuid')]))
                .count(),
            throwsA(invalidWithoutValue),
            reason: 'a count on a list of keys',
          );
        });
        expect(
          await noteTable.find(NoteId(Identifier.next())),
          isNull,
          reason: 'a well formed key that matches nothing is still null',
        );
      },
    );

    test('finds a jsonb value by a key it has, or a value it holds', () async {
      await asCaller(account(alice), () async {
        ok(
          await orderTable.insert(
            OrderDraft(
              id: OrderId(Identifier.next()),
              status: 'gift',
              total: 1,
              extra: const {
                'gift': true,
                'tags': ['red', 'small'],
              },
            ),
          ),
        );
        ok(await orderTable.insert(orderDraft(status: 'plain')));
        Future<List<String>> statuses(Filter<OrderWhere> filter) async => [
          for (final order in await orderTable.where(filter).get())
            order.status,
        ];
        expect(await statuses((o) => o.extra.hasKey('gift')), ['gift']);
        expect(
          await statuses(
            (o) => o.extra.includes({
              'tags': ['small'],
            }),
          ),
          ['gift'],
        );
        expect(
          await statuses((o) => o.extra.includes({'gift': false})),
          isEmpty,
        );
        expect(await statuses((o) => o.extra.isNull()), ['plain']);
      });
    });

    test(
      'finds a text anywhere, with or without its case, taken literally',
      () async {
        ok(
          await noteTable.insertAll([
            noteDraft('Buy MILK'),
            noteDraft('milk_shake 100%'),
            noteDraft('bread'),
          ]),
        );
        Future<List<String>> bodies(Filter<NoteWhere> filter) async => [
          for (final note
              in await noteTable.where(filter).order((o) => o.body).get())
            note.body,
        ];
        expect(await bodies((o) => o.body.contains('milk')), [
          'milk_shake 100%',
        ]);
        expect(
          await bodies((o) => o.body.containsIgnoringCase('MILK')),
          ['Buy MILK', 'milk_shake 100%'],
        );
        expect(await bodies((o) => o.body.contains('_shake 100%')), [
          'milk_shake 100%',
        ]);
        expect(await bodies((o) => o.body.contains('k_s%')), isEmpty);
      },
    );

    test('reads every row in batches, each by its own statement', () async {
      ok(
        await noteTable.insertAll([
          for (var i = 0; i < 7; i++) noteDraft('n$i'),
        ]),
      );
      final batches = await noteTable.all.inBatches(3).toList();
      expect([for (final batch in batches) batch.length], [3, 3, 1]);
      expect(
        {for (final batch in batches) ...batch.map((note) => note.body)},
        hasLength(7),
      );
      expect(() => noteTable.all.inBatches(0), throwsArgumentError);
    });

    test('takes a count of rows between one and the most a query reads', () {
      const past = QueryBase.maxRows + 1;
      for (final count in [0, past]) {
        expect(() => noteTable.all.limit(count), throwsArgumentError);
        expect(() => noteTable.all.sample(count), throwsArgumentError);
        expect(() => noteTable.all.inBatches(count), throwsArgumentError);
      }
      expect(noteTable.all.limit(QueryBase.maxRows), isNotNull);
      expect(noteTable.all.inBatches(1), isNotNull);
    });

    test(
      'reads every row once by cursor, while rows are added before it',
      () async {
        final seen = <String>[];
        await asCaller(account(alice), () async {
          for (final total in [5, 3, 3, 1, 4]) {
            ok(await orderTable.insert(orderDraft(total: total)));
          }
          final query = orderTable.all.order((o) => o.total, descending: true);
          var page = await query.pageAfter(CursorRequest(size: 2));
          seen.addAll(page.items.map((order) => '${order.total}'));
          ok(await orderTable.insert(orderDraft(total: 9)));
          while (page.next != null) {
            page = await query.pageAfter(
              CursorRequest(size: 2, after: page.next),
            );
            seen.addAll(page.items.map((order) => '${order.total}'));
          }
          expect(
            () => orderTable.all
                .order((o) => o.note)
                .pageAfter(
                  CursorRequest(size: 2),
                ),
            throwsArgumentError,
            reason: 'a column that accepts null has no place in a cursor',
          );
          await expectLater(
            query.pageAfter(CursorRequest(size: 2, after: 'forged')),
            throwsA(isA<Refusal>()),
          );
          for (final values in [
            ['five', 'not a key'],
            [5, 'not a key'],
            [1e300, Identifier.next()],
            [true, Identifier.next()],
          ]) {
            await expectLater(
              query.pageAfter(
                CursorRequest(
                  size: 2,
                  after: base64Url.encode(utf8.encode(jsonEncode(values))),
                ),
              ),
              throwsA(
                isA<Refusal>().having(
                  (r) => r.kind,
                  'kind',
                  RefusalKind.invalid,
                ),
              ),
              reason: 'a cursor holding $values is not one of ours',
            );
          }
        });
        expect(
          seen,
          ['5', '4', '3', '3', '1'],
          reason: 'the row added before the cursor neither repeats nor shifts',
        );
      },
    );

    test(
      'includes the rows that reference each row, under their own owner filter',
      () async {
        final (first, second) = await asCaller(account(alice), () async {
          final first = ok(await orderTable.insert(orderDraft(total: 1)));
          final second = ok(await orderTable.insert(orderDraft(total: 2)));
          ok(
            await orderLineTable.insert(
              OrderLineDraft(
                id: OrderLineId(Identifier.next()),
                orderId: first.id,
                quantity: 3,
              ),
            ),
          );
          return (first, second);
        });
        ok(
          await orderLineTable
              .unscoped(testSystem)
              .insert(
                OrderLineDraft(
                  id: OrderLineId(Identifier.next()),
                  ownerId: bob,
                  orderId: first.id,
                  quantity: 99,
                ),
              ),
        );
        ok(await noteTable.insert(noteDraft('gift', orderId: first.id)));
        final orders = await asCaller(
          account(alice),
          () => orderTable.all
              .order((o) => o.total)
              .include((o) => o.orderLines)
              .get(),
        );
        expect(
          [for (final (order, _) in orders) order.id],
          [first.id, second.id],
        );
        final (_, firstLines) = orders.first;
        expect(
          [for (final line in firstLines) line.quantity],
          [3],
          reason: "bob's line on alice's order stays out of her read",
        );
        expect(orders.last.$2, isEmpty);
        final large = await asCaller(
          account(alice),
          () => orderTable.all
              .order((o) => o.total)
              .include((o) => o.orderLines.where((l) => l.quantity.gt(5)))
              .get(),
        );
        expect(
          large.first.$2,
          isEmpty,
          reason: 'the line of 3 is filtered out of the inclusion',
        );
        expect(large, hasLength(2), reason: 'the orders all stay');
        final nested = await asCaller(
          account(alice),
          () => orderTable
              .where((o) => o.id.eq(first.id))
              .include((o) => o.orderLines.include((l) => l.order))
              .and((o) => o.notes)
              .get(),
        );
        final (order, lines, notes) = nested.single;
        final (line, lineOrder) = lines.single;
        expect(order.id, first.id);
        expect((line.quantity, lineOrder?.id), (3, first.id));
        expect([for (final note in notes) note.body], ['gift']);
        final bobs = await asCaller(
          account(bob),
          () => orderLineTable.all.include((l) => l.order).get(),
        );
        final (bobLine, bobOrder) = bobs.single;
        expect(bobLine.quantity, 99);
        expect(
          bobOrder,
          isNull,
          reason: "the order his line names is alice's, which bob cannot read",
        );
      },
    );

    test(
      'includes three levels deep and three relations side by side',
      () async {
        await asCaller(account(alice), () async {
          final order = ok(await orderTable.insert(orderDraft()));
          ok(
            await orderLineTable.insert(
              OrderLineDraft(
                id: OrderLineId(Identifier.next()),
                orderId: order.id,
                quantity: 1,
              ),
            ),
          );
          ok(await noteTable.insert(noteDraft('deep', orderId: order.id)));
          final rows = await orderTable.all
              .include(
                (o) => o.orderLines.include(
                  (l) => l.order.include((o) => o.notes),
                ),
              )
              .and((o) => o.notes)
              .and((o) => o.orderLines)
              .get();
          final (_, lines, notes, sameLines) = rows.single;
          final (_, (_, deepNotes)!) = lines.single;
          expect(deepNotes.single.body, 'deep');
          expect((notes.single.body, sameLines.length), ('deep', 1));
        });
      },
    );

    test(
      'includes three relations side by side inside a relation',
      () async {
        await asCaller(account(alice), () async {
          final order = ok(await orderTable.insert(orderDraft()));
          ok(
            await orderLineTable.insert(
              OrderLineDraft(
                id: OrderLineId(Identifier.next()),
                orderId: order.id,
                quantity: 4,
              ),
            ),
          );
          ok(await noteTable.insert(noteDraft('side', orderId: order.id)));
          final orders = await orderTable.all
              .include(
                (o) => o.orderLines
                    .include((l) => l.order)
                    .and((l) => l.owner)
                    .and((l) => l.order),
              )
              .get();
          final (_, lines) = orders.single;
          final (line, lineOrder, owner, again) = lines.single;
          expect(
            (line.quantity, lineOrder?.id, owner?.id, again?.id),
            (4, order.id, alice, order.id),
          );
          final linesWithOrder = await orderLineTable.all
              .include(
                (l) => l.order
                    .include((o) => o.notes)
                    .and((o) => o.orderLines)
                    .and((o) => o.orderLines.count),
              )
              .get();
          final (_, included) = linesWithOrder.single;
          final (sameOrder, notes, orderLines, lineCount) = included!;
          expect(
            (sameOrder.id, notes.single.body, orderLines.length, lineCount),
            (order.id, 'side', 1, 1),
          );
        });
      },
    );

    test(
      'selects typed values per row, under the order and the limit',
      () async {
        await asCaller(account(alice), () async {
          ok(await orderTable.insert(orderDraft(total: 30)));
          ok(await orderTable.insert(orderDraft(status: 'paid', total: 10)));
          ok(await orderTable.insert(orderDraft(status: 'paid', total: 20)));
          final rows = await orderTable.all
              .order((o) => o.total)
              .limit(2)
              .select(
                (r) => (
                  status: r.value((o) => o.status),
                  total: r.value((o) => o.total),
                ),
              );
          expect(rows, [
            (status: 'paid', total: 10),
            (status: 'paid', total: 20),
          ]);
        });
      },
    );

    test(
      'selects aggregates of every row the caller reaches, in one entry',
      () async {
        await asCaller(account(alice), () async {
          ok(await orderTable.insert(orderDraft(total: 30)));
          ok(await orderTable.insert(orderDraft(total: 10)));
        });
        await asCaller(
          account(bob),
          () async => ok(await orderTable.insert(orderDraft(total: 500))),
        );
        final summary = await asCaller(
          account(alice),
          () => orderTable.all.select(
            (r) => (
              orders: r.count(),
              total: r.sum((o) => o.total),
              mean: r.avg((o) => o.total),
              least: r.min((o) => o.total),
              latest: r.max((o) => o.createdAt),
            ),
          ),
        );
        expect(summary.single.orders, 2);
        expect(summary.single.total, 40);
        expect(summary.single.mean, 20.0);
        expect(summary.single.least, 10);
        expect(summary.single.latest, isA<DateTime>());
      },
    );

    test('groups by one column then another, each group typed', () async {
      await asCaller(account(alice), () async {
        ok(await orderTable.insert(orderDraft(total: 1)));
        ok(await orderTable.insert(orderDraft(total: 2)));
        ok(await orderTable.insert(orderDraft(status: 'paid', total: 5)));
      });
      final groups = await asCaller(
        account(alice),
        () => orderTable.all
            .groupBy((o) => o.status)
            .groupBy((o) => o.ownerId)
            .select(
              (g) => (
                status: g.value((o) => o.status),
                owner: g.value((o) => o.ownerId),
                orders: g.count(),
                total: g.sum((o) => o.total),
              ),
            ),
      );
      expect(
        {for (final group in groups) group.status: (group.orders, group.total)},
        {'new': (2, 3), 'paid': (1, 5)},
      );
      expect(groups.map((group) => group.owner).toSet(), {alice});
      expect(
        await asCaller(
          account(bob),
          () =>
              orderTable.all.groupBy((o) => o.status).select((g) => g.count()),
        ),
        isEmpty,
        reason: "bob reaches none of alice's rows",
      );
    });

    test(
      'refuses a select that asks for another value on a later run',
      () async {
        var runs = 0;
        await expectLater(
          noteTable.all.select(
            (r) => runs++ == 0 ? r.count() : r.max((o) => o.body)?.length ?? 0,
          ),
          throwsStateError,
        );
        runs = 0;
        await expectLater(
          noteTable.all.select(
            (r) => runs++ == 0 ? r.count() : r.value((o) => o.body).length,
          ),
          throwsStateError,
          reason: 'a value read only after the aggregates were recorded',
        );
      },
    );

    test(
      'refuses a select that mixes a value per row with an aggregate',
      () async {
        await asCaller(account(alice), () async {
          ok(await orderTable.insert(orderDraft()));
          await expectLater(
            orderTable.all.select((r) => (r.value((o) => o.status), r.count())),
            throwsStateError,
          );
          await expectLater(
            orderTable.all
                .groupBy((o) => o.status)
                .select((g) => g.value((o) => o.total)),
            throwsStateError,
          );
        });
      },
    );

    test('counts, finds and sums the rows a caller reaches', () async {
      await asCaller(account(alice), () async {
        ok(await orderTable.insert(orderDraft()));
        ok(await orderTable.insert(orderDraft(status: 'paid', total: 250)));
      });
      await asCaller(
        account(bob),
        () async => ok(await orderTable.insert(orderDraft(total: 999))),
      );
      await asCaller(account(alice), () async {
        expect(await orderTable.all.count(), 2, reason: "bob's row is out");
        expect(await orderTable.all.sum((o) => o.total), 350);
        expect(await orderTable.where((o) => o.status.eq('paid')).count(), 1);
        expect(
          await orderTable.where((o) => o.status.eq('paid')).exists(),
          isTrue,
        );
        expect(
          await orderTable.where((o) => o.status.eq('lost')).exists(),
          isFalse,
        );
        expect(
          await orderTable
              .where((o) => o.status.eq('lost'))
              .sum((o) => o.total),
          0,
        );
        expect(
          await orderTable.all.order((o) => o.total).limit(1).count(),
          2,
          reason: 'a limit changes what get reads, not how many match',
        );
      });
    });

    test('a read without limit refuses more than the bound', () async {
      for (var batch = 0; batch < 2; batch++) {
        ok(
          await noteTable.insertAll([
            for (var i = 0; i < 501; i++) noteDraft('note-$batch-$i'),
          ]),
        );
      }
      await expectLater(noteTable.all.get(), throwsA(isA<UnsafeQueryError>()));
      expect(await noteTable.all.limit(10).get(), hasLength(10));
    });

    test('a page says whether another follows', () async {
      ok(
        await noteTable.insertAll([
          noteDraft('c'),
          noteDraft('a'),
          noteDraft('b'),
        ]),
      );
      final request = PageRequest(offset: 0, size: 2);
      final page = await noteTable.all.order((o) => o.body).page(request);
      expect(page.items.map((note) => note.body), ['a', 'b']);
      expect(page.hasMore, isTrue);
    });

    test('one refuses two matching rows', () async {
      ok(
        await noteTable.insertAll([
          noteDraft('prefix-1'),
          noteDraft('prefix-2'),
        ]),
      );
      await expectLater(
        noteTable.where((o) => o.body.startsWith('prefix-')).one(),
        throwsStateError,
      );
    });

    test('orders by a column, newest first', () async {
      await asCaller(account(alice), () async {
        for (final status in ['first', 'second']) {
          ok(await orderTable.insert(orderDraft(status: status)));
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        final rows = await orderTable.all
            .order((o) => o.createdAt, descending: true)
            .get();
        expect(rows.map((r) => r.status), ['second', 'first']);
      });
    });
  });

  group('samples', () {
    test(
      'writes a sample draft as it is, a value given replacing its sample',
      () async {
        await asCaller(account(alice), () async {
          final order = ok(await orderTable.insert(OrderDraft.sample()));
          expect(
            (order.ownerId, order.total, order.status),
            (alice, 0, 'sample'),
          );
          final paid = ok(
            await orderTable.insert(
              OrderDraft.sample(status: 'paid', total: 5),
            ),
          );
          expect((paid.status, paid.total), ('paid', 5));
          final line = ok(
            await orderLineTable.insert(
              OrderLineDraft.sample(orderId: order.id),
            ),
          );
          expect(line.orderId, order.id, reason: 'a reference is given');
        });
        expect(
          await bookingTable.insert(BookingDraft.sample(cardId: 'card_1')),
          isA<Rejected<Booking>>(),
          reason:
              'a rule between columns is for the test to meet, not the sample',
        );
        ok(
          await bookingTable.insert(
            BookingDraft.sample(
              cardId: 'card_1',
              endsAt: DateTime.utc(2026, 1, 2),
            ),
          ),
        );
      },
    );
  });
}
