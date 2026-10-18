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

import 'package:scribe/scribe.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../models/gen/capabilities/database.dart';
import '../support/shop_database.dart';

void main() {
  useShopDatabase();

  group('conditions on relations', () {
    test('keeps the rows that have, or lack, related rows', () async {
      final (a, b, c) = await asCaller(account(alice), () async {
        final a = ok(await orderTable.insert(orderDraft(total: 1)));
        final b = ok(
          await orderTable.insert(orderDraft(total: 2, status: 'paid')),
        );
        final c = ok(await orderTable.insert(orderDraft(total: 3)));
        ok(
          await orderLineTable.insertAll([
            OrderLineDraft(
              id: OrderLineId(Identifier.next()),
              orderId: a.id,
              quantity: 3,
            ),
            OrderLineDraft(
              id: OrderLineId(Identifier.next()),
              orderId: b.id,
              quantity: 9,
            ),
          ]),
        );
        return (a, b, c);
      });
      ok(
        await orderLineTable
            .unscoped(testSystem)
            .insert(
              OrderLineDraft(
                id: OrderLineId(Identifier.next()),
                ownerId: bob,
                orderId: a.id,
                quantity: 99,
              ),
            ),
      );
      Future<List<int>> totals(Filter<OrderWhere> filter) => asCaller(
        account(alice),
        () async => [
          for (final order
              in await orderTable.where(filter).order((o) => o.total).get())
            order.total,
        ],
      );
      expect(
        await totals((o) => o.orderLines.some((l) => l.quantity.gt(5))),
        [2],
        reason: "bob's line of 99 on order 1 is not alice's to count",
      );
      expect(await totals((o) => o.orderLines.some()), [1, 2]);
      expect(await totals((o) => o.orderLines.none()), [3]);
      expect(
        await totals((o) => o.orderLines.none((l) => l.quantity.gt(5))),
        [1, 3],
      );
      final counted = await asCaller(
        account(alice),
        () => orderTable.all
            .order((o) => o.total)
            .include((o) => o.orderLines.count)
            .and((o) => o.orderLines.where((l) => l.quantity.gt(5)).count)
            .get(),
      );
      expect(
        [
          for (final (order, lines, large) in counted)
            (order.total, lines, large),
        ],
        [(1, 1, 0), (2, 1, 1), (3, 0, 0)],
        reason: "bob's line on order 1 is not alice's to count",
      );
      final paidLines = await asCaller(
        account(alice),
        () => orderLineTable
            .where((l) => l.order.matches((o) => o.status.eq('paid')))
            .get(),
      );
      expect([for (final line in paidLines) line.orderId], [b.id]);
      expect(
        await orderTable
            .unscoped(testSystem)
            .where((o) => o.orderLines.some((l) => l.quantity.gt(50)))
            .count(),
        1,
        reason: 'past the owner filter, the line of bob counts',
      );
      expect(c.total, 3);
    });

    test('keeps the groups whose aggregates meet a having', () async {
      await asCaller(account(alice), () async {
        ok(await orderTable.insert(orderDraft(total: 1)));
        ok(await orderTable.insert(orderDraft(total: 5, status: 'paid')));
      });
      await asCaller(account(bob), () async {
        ok(await orderTable.insert(orderDraft(total: 3)));
      });
      final grouped = orderTable
          .unscoped(testSystem)
          .all
          .groupBy((o) => o.ownerId);
      Future<List<(CustomerId, int, int)>> read(
        GroupedQuery<Order, OrderWhere, OrderUpdate> groups,
      ) => groups.select(
        (g) => (
          g.value((o) => o.ownerId),
          g.count(),
          g.countDistinct((o) => o.status),
        ),
      );
      expect(await read(grouped.having((h) => h.count().gt(1))), [
        (alice, 2, 2),
      ]);
      expect(
        await read(grouped.having((h) => h.sum((o) => o.total).lte(3))),
        [(bob, 1, 1)],
      );
      expect(
        await read(
          grouped.having((h) => h.count().eq(1)..sum((o) => o.total).gt(5)),
        ),
        isEmpty,
      );
    });

    test('groups rows by the month of a time', () async {
      await asCaller(account(alice), () async {
        for (final total in [1, 2, 3]) {
          ok(await orderTable.insert(orderDraft(total: total)));
        }
      });
      await Postgres.unscopedSql(
        testSystem,
        "UPDATE orders SET created_at = timestamptz '2026-01-15 10:00Z' "
        'WHERE total = 1',
      );
      await Postgres.unscopedSql(
        testSystem,
        "UPDATE orders SET created_at = timestamptz '2026-02-03 23:30Z' "
        'WHERE total > 1',
      );
      final months = await orderTable
          .unscoped(testSystem)
          .all
          .groupByTime((o) => o.createdAt, TimeUnit.month)
          .select(
            (g) => (
              g.time((o) => o.createdAt, TimeUnit.month),
              g.count(),
            ),
          );
      expect(months.toSet(), {
        (DateTime.utc(2026), 1),
        (DateTime.utc(2026, 2), 2),
      });
    });

    test(
      'explains the plan of a query, and estimates the rows of a table',
      () async {
        final plan = await asCaller(
          account(alice),
          () => orderTable.where((o) => o.status.eq('paid')).explain(),
        );
        expect(plan, contains('orders'));
        expect(plan, contains('Limit'));
        await Postgres.unscopedSql(testSystem, 'ANALYZE orders');
        expect(
          await Postgres.estimatedRows(testSystem, orderTable.schema),
          greaterThanOrEqualTo(0),
        );
      },
    );

    test('keeps the first row of each owner with distinctOn', () async {
      await asCaller(account(alice), () async {
        ok(await orderTable.insert(orderDraft(total: 1)));
        ok(await orderTable.insert(orderDraft(total: 5)));
      });
      await asCaller(account(bob), () async {
        ok(await orderTable.insert(orderDraft(total: 3)));
      });
      final all = orderTable.unscoped(testSystem).all;
      final top = await all
          .order((o) => o.ownerId)
          .order((o) => o.total, descending: true)
          .distinctOn((o) => o.ownerId)
          .get();
      expect(
        {for (final order in top) order.ownerId: order.total},
        {alice: 5, bob: 3},
      );
      expect(
        () => all.order((o) => o.total).distinctOn((o) => o.ownerId).get(),
        throwsStateError,
        reason: 'the distinct column opens the order',
      );
      expect(
        () => all.order((o) => o.ownerId).distinctOn((o) => o.ownerId).count(),
        throwsStateError,
      );
    });

    test('places the nulls of an order, and samples rows at random', () async {
      await asCaller(account(alice), () async {
        for (final (total, note) in [(1, 'b'), (2, null), (3, 'a')]) {
          final order = ok(await orderTable.insert(orderDraft(total: total)));
          if (note != null) {
            ok(
              await orderTable
                  .where((o) => o.id.eq(order.id))
                  .update((o) => o.note(note)),
            );
          }
        }
        Future<List<int>> totals(Nulls nulls) async => [
          for (final order
              in await orderTable.all.order((o) => o.note, nulls: nulls).get())
            order.total,
        ];
        expect(await totals(Nulls.first), [2, 3, 1]);
        expect(await totals(Nulls.last), [3, 1, 2]);
        final picks = await orderTable.all.sample(2);
        expect({for (final order in picks) order.id}, hasLength(2));
        expect(
          await orderTable.where((o) => o.total.gt(2)).sample(5),
          hasLength(1),
          reason: 'a sample stays within the rows of the query',
        );
        expect(() => orderTable.all.sample(0), throwsArgumentError);
      });
    });

    test('refuses a condition, and compares two columns of a row', () async {
      await asCaller(account(alice), () async {
        ok(await orderTable.insert(orderDraft(total: 1)));
        ok(await orderTable.insert(orderDraft(total: 2, status: 'paid')));
        final noted = ok(await orderTable.insert(orderDraft(total: 3)));
        ok(
          await orderTable
              .where((o) => o.id.eq(noted.id))
              .update((o) => o.note('gift')),
        );
        Future<List<int>> totals(Filter<OrderWhere> filter) async => [
          for (final order
              in await orderTable.where(filter).order((o) => o.total).get())
            order.total,
        ];
        expect(await totals((o) => o.not((o) => o.status.eq('paid'))), [1, 3]);
        expect(
          await totals((o) => o.not((o) => o.note.eq('gift'))),
          [1, 2],
          reason: 'a null note is not gift, so the row is kept',
        );
        expect(
          await totals(
            (o) => o.not((o) => o.status.eq('new')..total.gt(2)),
          ),
          [1, 2],
          reason: 'not both new and above 2',
        );
      });
      final start = DateTime.utc(2026, 10, 3, 9);
      ok(
        await bookingTable.insert(
          BookingDraft(
            id: BookingId(Identifier.next()),
            startsAt: start,
            endsAt: start.add(const Duration(hours: 1)),
            code: 'CC',
            cardId: 'card_1',
          ),
        ),
      );
      expect(
        await bookingTable.where((o) => o.endsAt.gtColumn(o.startsAt)).count(),
        1,
      );
      expect(
        await bookingTable.where((o) => o.startsAt.gteColumn(o.endsAt)).count(),
        0,
      );
      expect(
        await bookingTable
            .where((o) => o.startsAt.eqColumn(o.startsAt))
            .count(),
        1,
      );
    });

    test(
      'filters the related rows of a guarded table from an open one',
      () async {
        await asCaller(account(bob), () async {
          final article = ok(
            await articleTable.insert(
              ArticleDraft(id: ArticleId(Identifier.next()), title: 'b'),
            ),
          );
          ok(
            await favoriteTable.insert(
              FavoriteDraft(articleId: article.id, label: 'b'),
            ),
          );
        });
        final customers = await asCaller(
          account(alice),
          () => customerTable.where((o) => o.favorites.some()).count(),
        );
        expect(
          customers,
          0,
          reason: 'the favorite of bob is not for alice to see',
        );
        expect(
          await customerTable
              .unscoped(testSystem)
              .where((o) => o.favorites.some())
              .count(),
          1,
        );
      },
    );
  });

  group('reference to a unique column', () {
    test('references a row by a unique column, and reads it back', () async {
      ok(await noteTable.insert(noteDraft('gift')));
      NoteTagDraft tag(String body) => NoteTagDraft(
        id: NoteTagId(Identifier.next()),
        noteBody: body,
        tag: 'red',
      );
      ok(await noteTagTable.insert(tag('gift')));
      expect(
        refusalKind(await noteTagTable.insert(tag('missing'))),
        RefusalKind.conflict,
        reason: 'no note holds that body',
      );
      final notes = await noteTable.all.include((o) => o.noteTags).get();
      expect(notes.single.$2.single.tag, 'red');
      final tags = await noteTagTable.all.include((o) => o.noteBodyRow).get();
      expect(tags.single.$2?.body, 'gift');
      ok(await noteTable.all.entireTable().delete());
      expect(await noteTagTable.all.count(), 0, reason: 'the cascade follows');
    });
  });

  group('key of several columns', () {
    test('finds, writes and pages rows by a key of two columns', () async {
      await asCaller(account(alice), () async {
        final articles = [
          for (final title in ['a', 'b', 'c'])
            ok(
              await articleTable.insert(
                ArticleDraft(id: ArticleId(Identifier.next()), title: title),
              ),
            ),
        ];
        ok(
          await favoriteTable.insertAll([
            for (final article in articles)
              FavoriteDraft(articleId: article.id, label: article.title),
          ]),
        );
        final first = articles.first.id;
        final found = await favoriteTable.find((alice, first));
        expect(found?.label, 'a');
        expect(await favoriteTable.find((bob, first)), isNull);
        expect(
          refusalKind(
            await favoriteTable.insert(
              FavoriteDraft(articleId: first, label: 'again'),
            ),
          ),
          RefusalKind.conflict,
          reason: 'the pair is the key',
        );
        final replaced = ok(
          await favoriteTable.upsert(
            FavoriteDraft(articleId: first, label: 'replaced'),
          ),
        );
        expect((replaced.label, replaced.version), ('replaced', 2));
        expect(
          ok(
            await favoriteTable.updateEach([
              ((alice, articles[1].id), (o) => o.label('B')),
              ((alice, articles[2].id), (o) => o.label('C')),
            ]),
          ),
          2,
        );
        final stale = (await favoriteTable.find((alice, first)))!;
        ok(await favoriteTable.updateIfUnchanged(stale, (o) => o.label('1')));
        expect(
          refusalKind(
            await favoriteTable.updateIfUnchanged(stale, (o) => o.label('2')),
          ),
          RefusalKind.conflict,
        );
        final firstPage = await favoriteTable.all
            .order((o) => o.label)
            .pageAfter(CursorRequest(size: 2));
        final secondPage = await favoriteTable.all
            .order((o) => o.label)
            .pageAfter(CursorRequest(size: 2, after: firstPage.next));
        expect(
          [
            for (final row in [...firstPage.items, ...secondPage.items])
              row.label,
          ],
          ['1', 'B', 'C'],
        );
      });
      await Postgres.verify([favoriteTable.schema]);
    });

    test('reads the rows of another table through a join table', () async {
      await asCaller(account(alice), () async {
        final articles = [
          for (final title in ['first', 'second'])
            ok(
              await articleTable.insert(
                ArticleDraft(id: ArticleId(Identifier.next()), title: title),
              ),
            ),
        ];
        ok(
          await favoriteTable.insertAll([
            for (final article in articles)
              FavoriteDraft(articleId: article.id, label: article.title),
          ]),
        );
        final rows = await customerTable
            .where((o) => o.id.eq(alice))
            .include((o) => o.favorites.through((f) => f.article))
            .get();
        final (customer, liked) = rows.single;
        expect(customer.id, alice);
        expect([for (final a in liked) a.title]..sort(), ['first', 'second']);
      });
      final bobs = await asCaller(
        account(bob),
        () => customerTable.all
            .include((o) => o.favorites.through((f) => f.article))
            .get(),
      );
      expect(
        [for (final (_, liked) in bobs) ...liked],
        isEmpty,
        reason: "alice's favorites stay hers",
      );
    });

    test('keeps a row to a pair that exists, and goes with it', () async {
      await asCaller(account(alice), () async {
        final article = ok(
          await articleTable.insert(
            ArticleDraft(id: ArticleId(Identifier.next()), title: 't'),
          ),
        );
        FavoriteNoteDraft note() => FavoriteNoteDraft(
          id: FavoriteNoteId(Identifier.next()),
          articleId: article.id,
          body: 'later',
        );
        expect(
          refusalKind(await favoriteNoteTable.insert(note())),
          RefusalKind.conflict,
          reason: 'alice has not favorited the article yet',
        );
        ok(
          await favoriteTable.insert(
            FavoriteDraft(articleId: article.id, label: 'x'),
          ),
        );
        ok(await favoriteNoteTable.insert(note()));
        ok(
          await favoriteTable.where((o) => o.articleId.eq(article.id)).delete(),
        );
        expect(await favoriteNoteTable.all.count(), 0);
      });
      await Postgres.verify([favoriteNoteTable.schema]);
      await Postgres.unscopedSql(
        testSystem,
        'ALTER TABLE favorite_notes DROP CONSTRAINT '
        'favorite_notes_customer_id_article_id_fkey',
      );
      await expectLater(
        Postgres.verify([favoriteNoteTable.schema]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            contains(
              'favorite_notes has no foreign key (customer_id, article_id) to '
              'favorites',
            ),
          ),
        ),
      );
      await Postgres.unscopedSql(
        testSystem,
        'ALTER TABLE favorite_notes ADD '
        '${favoriteNoteTable.schema.foreignKeys.single.sql}',
      );
      await Postgres.verify([favoriteNoteTable.schema]);
    });
  });
}
