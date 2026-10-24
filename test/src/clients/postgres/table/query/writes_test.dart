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

import '../../models/gen/capabilities/database.dart';
import '../../support/shop_database.dart';

void main() {
  useShopDatabase();

  group('writes', () {
    test(
      'refuses a value its column cannot read as invalid, naming no value',
      () async {
        final note = ok(await noteTable.insert(noteDraft('kept')));
        final row = noteTable.where((o) => o.id.eq(note.id));
        final results = {
          'an insert of NUL': await noteTable.insert(
            noteDraft('secret\u0000'),
          ),
          'an update to NUL': await row.update((o) => o.body('secret\u0000')),
          'an upsert of NUL': await noteTable.upsert(
            NoteDraft(id: note.id, body: 'secret\u0000'),
          ),
          'an update under a condition holding NUL': await noteTable
              .where((o) => o.body.eq('secret\u0000'))
              .update((o) => o.body('other')),
          'a key that is not a uuid': await noteTable.insert(
            const NoteDraft(id: NoteId('secret-key'), body: 'other'),
          ),
        };
        for (final MapEntry(key: label, value: result) in results.entries) {
          expect(
            switch (result) {
              Rejected(:final refusal) => (
                refusal.kind,
                refusal.message.contains('secret'),
              ),
              Written() => null,
            },
            (RefusalKind.invalid, false),
            reason: label,
          );
        }
        expect(
          (await noteTable.find(note.id))?.body,
          'kept',
          reason: 'no refused write changed the row',
        );
      },
    );

    test(
      'counts each batch write in the version and the time of change',
      () async {
        final first = ok(await noteTable.insert(noteDraft('first')));
        final upserted = ok(
          await noteTable.upsertAll([
            NoteDraft(id: first.id, body: 'upserted'),
          ]),
        ).single;
        expect(
          (upserted.body, upserted.version),
          ('upserted', 2),
          reason: 'an upsert that replaces counts a write',
        );
        expect(upserted.changedAt.isAfter(first.changedAt), isTrue);
        expect(
          ok(await noteTable.updateEach([(first.id, (o) => o.body('each'))])),
          1,
        );
        final updated = (await noteTable.find(first.id))!;
        expect((updated.body, updated.version), ('each', 3));
        expect(updated.changedAt.isAfter(upserted.changedAt), isTrue);
        ok(
          await noteTable
              .where((o) => o.id.eq(first.id))
              .update(
                (o) => o.body('one'),
              ),
        );
        expect((await noteTable.find(first.id))!.version, 4);
      },
    );

    test(
      'sets other values on each row by its key, in one statement',
      () async {
        final (mine, also) = await asCaller(account(alice), () async {
          final mine = ok(await orderTable.insert(orderDraft()));
          final also = ok(await orderTable.insert(orderDraft()));
          return (mine, also);
        });
        final bobs = await asCaller(
          account(bob),
          () async => ok(await orderTable.insert(orderDraft())),
        );
        final changed = await asCaller(
          account(alice),
          () => orderTable.updateEach([
            (mine.id, (o) => o.status('shipped')..note('fast')),
            (also.id, (o) => o.status('cancelled')..note(null)),
            (bobs.id, (o) => o.status('stolen')..note('x')),
          ]),
        );
        expect(ok(changed), 2, reason: "bob's row stays out of alice's write");
        final rows = {
          for (final order in await orderTable.unscoped(testSystem).all.get())
            order.id: (order.status, order.note),
        };
        expect(rows[mine.id], ('shipped', 'fast'));
        expect(rows[also.id], ('cancelled', null));
        expect(rows[bobs.id], ('new', null));
        expect(
          () => orderTable.updateEach([
            (mine.id, (o) => o.status('a')),
            (also.id, (o) => o.note('b')),
          ]),
          throwsArgumentError,
          reason: 'every row sets the same columns',
        );
      },
    );

    test(
      'adds to a column in the database, losing no concurrent write',
      () async {
        await asCaller(account(alice), () async {
          final order = ok(await orderTable.insert(orderDraft()));
          final one = orderTable.where((o) => o.id.eq(order.id));
          await Future.wait([
            for (var i = 0; i < 10; i++)
              one.update((o) => o.incrementTotal(-1)),
          ]);
          expect((await orderTable.find(order.id))?.total, 90);
          ok(await one.update((o) => o.status('paid')..incrementTotal(5)));
          final read = (await orderTable.find(order.id))!;
          expect((read.status, read.total), ('paid', 95));
          expect(
            refusalKind(await one.update((o) => o.incrementTotal(1 << 31))),
            RefusalKind.invalid,
            reason: 'a sum past the range of the column is refused',
          );
        });
      },
    );

    test(
      'writes over the row of the same unique value, keeping its key',
      () async {
        final first = ok(await noteTable.insert(noteDraft('same body')));
        final replaced = ok(
          await noteTable.upsertByBody(
            NoteDraft(id: NoteId(Identifier.next()), body: 'same body'),
          ),
        );
        expect(replaced.id, first.id, reason: 'the row keeps its key');
        expect(replaced.version, 2, reason: 'the write counted');
        final created = ok(
          await noteTable.upsertByBody(
            NoteDraft(id: NoteId(Identifier.next()), body: 'other body'),
          ),
        );
        expect(created.id, isNot(first.id));
        expect(await noteTable.all.count(), 2);
      },
    );

    test(
      'finds a row by a unique column, on the table and on a session',
      () async {
        final kept = ok(await noteTable.insert(noteDraft('unique body')));
        expect((await noteTable.findByBody('unique body'))?.id, kept.id);
        expect(
          (await noteTable.findByBody('unique body'))?.id,
          kept.id,
        );
        expect(await noteTable.findByBody('no such body'), isNull);
      },
    );

    test(
      'a value its column cannot hold is refused before it is sent, naming its field',
      () async {
        final inserted = await asCaller(
          account(alice),
          () => orderTable.insert(orderDraft(total: 1 << 31)),
        );
        expect(refusalKind(inserted), RefusalKind.invalid);
        expect((inserted as Rejected<Order>).refusal.field, 'total');
        final order = await asCaller(
          account(alice),
          () async => ok(await orderTable.insert(orderDraft())),
        );
        final updated = await orderTable
            .unscoped(testSystem)
            .where((o) => o.id.eq(order.id))
            .update((o) => o.total(1 << 31));
        expect(refusalKind(updated), RefusalKind.invalid);
        expect(
          (await orderTable.unscoped(testSystem).find(order.id))?.total,
          order.total,
        );
      },
    );

    test('a note follows its order out, and names only an order', () async {
      final order = await asCaller(
        account(alice),
        () async => ok(await orderTable.insert(orderDraft())),
      );
      ok(await noteTable.insert(noteDraft('kept', orderId: order.id)));
      final stray = await noteTable.insert(
        noteDraft('stray', orderId: OrderId(Identifier.next())),
      );
      expect(refusalKind(stray), RefusalKind.conflict);
      ok(
        await orderTable
            .unscoped(testSystem)
            .where((o) => o.id.eq(order.id))
            .delete(),
      );
      expect(await noteTable.all.get(), isEmpty);
    });

    test(
      'a unique refusal is a conflict that names no constraint',
      () async {
        ok(await noteTable.insert(noteDraft('same')));
        final duplicate = await noteTable.insert(noteDraft('same'));
        expect(refusalKind(duplicate), RefusalKind.conflict);
        expect(
          (duplicate as Rejected<Note>).refusal.message,
          isNot(contains('notes_body_key')),
        );
      },
    );

    test(
      'a value the typed rule of its column refuses is invalid before it is sent',
      () async {
        final negative = await asCaller(
          account(alice),
          () => orderTable.insert(orderDraft(total: -1)),
        );
        expect(refusalKind(negative), RefusalKind.invalid);
        expect((negative as Rejected<Order>).refusal.field, 'total');
        expect(
          await asCaller(account(alice), () => orderTable.all.count()),
          0,
          reason: 'nothing reached the database',
        );
      },
    );

    test('a value with SQL in it is stored verbatim', () async {
      const hostile = "x'); DROP TABLE notes; --";
      ok(await noteTable.insert(noteDraft(hostile)));
      expect(
        (await noteTable.where((o) => o.body.eq(hostile)).one())?.body,
        hostile,
      );
    });

    test('a where without a condition is refused', () {
      expect(() => noteTable.where((o) => o), throwsArgumentError);
      expect(() => noteTable.all.where((o) => o), throwsArgumentError);
    });

    test('insertAll writes every row or none', () async {
      final result = await noteTable.insertAll([
        noteDraft('a'),
        noteDraft('b'),
        noteDraft('a'),
      ]);
      expect(refusalKind(result), RefusalKind.conflict);
      expect(await noteTable.all.get(), isEmpty);
    });
  });

  group('writes of several rows', () {
    test(
      'inserts the missing rows, upserts all or none, deletes by keys',
      () async {
        await asCaller(account(alice), () async {
          final first = ok(await orderTable.insert(orderDraft(total: 1)));
          final again = orderDraft(total: 9);
          final fresh = OrderDraft(
            id: OrderId(Identifier.next()),
            status: 'new',
            total: 2,
          );
          final added = ok(
            await orderTable.insertMissing([
              OrderDraft(id: first.id, status: 'new', total: 5),
              fresh,
            ]),
          );
          expect(
            [for (final order in added) order.total],
            [2],
            reason: 'the order whose key is taken is passed over',
          );
          final upserted = ok(
            await orderTable.upsertAll([
              OrderDraft(id: first.id, status: 'paid', total: 7),
              again,
            ]),
          );
          expect({for (final order in upserted) order.total}, {7, 9});
          expect((await orderTable.find(first.id))!.status, 'paid');
          expect(
            ok(await orderTable.deleteEach([first.id, fresh.id, again.id])),
            3,
          );
          expect(await orderTable.all.count(), 0);
        });
        final bobs = await asCaller(
          account(bob),
          () async => ok(await orderTable.insert(orderDraft(total: 4))),
        );
        await asCaller(account(alice), () async {
          final mine = orderDraft(total: 1);
          expect(
            refusalKind(
              await orderTable.upsertAll([
                mine,
                OrderDraft(id: bobs.id, status: 'stolen', total: 0),
              ]),
            ),
            RefusalKind.denied,
            reason: "an upsert cannot take bob's order",
          );
          expect(
            await orderTable.all.count(),
            0,
            reason: 'all or none: her own order was not written either',
          );
          expect(ok(await orderTable.deleteEach([bobs.id])), 0);
        });
      },
    );

    test(
      'refuses as invalid an upsert of a list that holds one key twice, and '
      'leaves the transaction usable',
      () async {
        final first = ok(await noteTable.insert(noteDraft('first')));
        final twice = [
          NoteDraft(id: first.id, body: 'once'),
          NoteDraft(id: first.id, body: 'twice'),
        ];
        expect(
          refusalKind(await noteTable.upsertAll(twice)),
          RefusalKind.invalid,
          reason: 'outside a transaction',
        );
        final inside = await Database.transaction(() async {
          final refused = refusalKind(await noteTable.upsertAll(twice));
          ok(await noteTable.insert(noteDraft('after')));
          return refused;
        });
        expect(inside, RefusalKind.invalid, reason: 'inside a transaction');
        expect(
          {for (final note in await noteTable.all.get()) note.body},
          {'first', 'after'},
          reason: 'the refused upsert wrote nothing, the next write committed',
        );
      },
    );
  });
}
