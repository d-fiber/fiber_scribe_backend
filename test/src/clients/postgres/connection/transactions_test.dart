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

import 'package:postgres/postgres.dart' as pg;
import 'package:scribe/scribe.dart';
import 'package:scribe/src/clients/postgres/connection/transaction.dart';
import 'package:scribe/src/clients/postgres/protection/owner/row_scope.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../models/gen/capabilities/database.dart';
import '../support/shop_database.dart';

void main() {
  useShopDatabase();

  group('transactions', () {
    test(
      'runs a serializable transaction again when another made it unsafe',
      () async {
        var runs = 0;
        final counted = Completer<void>();
        final otherCommitted = Completer<void>();
        final first = Postgres.serializable(() async {
          runs++;
          final seen = await noteTable.all.count();
          if (runs == 1) {
            counted.complete();
            await otherCommitted.future;
          }
          ok(await noteTable.insert(noteDraft('note $seen')));
        });
        await counted.future;
        await Postgres.serializable(() async {
          final seen = await noteTable.all.count();
          ok(await noteTable.insert(noteDraft('other $seen')));
        });
        otherCommitted.complete();
        await first;
        expect(runs, 2, reason: 'the first counted rows the other then wrote');
        expect(
          (await noteTable.all.order((o) => o.body).get()).map((n) => n.body),
          ['note 1', 'other 0'],
        );
        await expectLater(
          Postgres.transaction(
            () => Postgres.serializable(() async {}),
          ),
          throwsStateError,
        );
      },
    );

    test('refuses to write over a row changed since it was read', () async {
      final read = ok(await noteTable.insert(noteDraft('draft')));
      expect(read.version, 1);
      final saved = ok(
        await noteTable.updateIfUnchanged(read, (o) => o.body('reviewed')),
      );
      expect((saved.body, saved.version), ('reviewed', 2));
      expect(
        saved.changedAt.isAfter(read.changedAt),
        isTrue,
        reason: 'the database sets the time of each write',
      );
      expect(
        refusalKind(
          await noteTable.updateIfUnchanged(read, (o) => o.body('stale')),
        ),
        RefusalKind.conflict,
        reason: 'the row was read at version 1, and is at 2',
      );
      ok(
        await noteTable
            .where((o) => o.id.eq(read.id))
            .update((o) => o.body('again')),
      );
      expect((await noteTable.find(read.id))?.version, 3);
      expect(
        refusalKind(await noteTable.deleteIfUnchanged(saved)),
        RefusalKind.conflict,
      );
      final current = (await noteTable.find(read.id))!;
      ok(await noteTable.deleteIfUnchanged(current));
      expect(await noteTable.find(read.id), isNull);
    });

    test('a locked row waits for its transaction, or is skipped', () async {
      final note = ok(await noteTable.insert(noteDraft('locked')));
      final held = Completer<void>();
      final release = Completer<void>();
      final first = Postgres.transaction(() async {
        await noteTable.where((o) => o.id.eq(note.id)).forUpdate().one();
        held.complete();
        await release.future;
        ok(
          await noteTable
              .where((o) => o.id.eq(note.id))
              .update((o) => o.body('first')),
        );
      });
      await held.future;
      expect(
        await Postgres.transaction(
          () => noteTable.all.skipLocked().get(),
        ),
        isEmpty,
        reason: 'a worker passes over the row another holds',
      );
      final second = Postgres.transaction(() async {
        final row = await noteTable
            .where((o) => o.id.eq(note.id))
            .forUpdate()
            .one();
        return row?.body;
      });
      release.complete();
      await first;
      expect(
        await second,
        'first',
        reason: 'the second lock waited, then read the committed change',
      );
      await expectLater(
        noteTable.all.forUpdate().get(),
        throwsStateError,
        reason: 'a lock outside a transaction would end at once',
      );
    });

    test(
      'raw SQL inside a transaction commits and rolls back with it',
      () async {
        await expectLater(
          Postgres.transaction(() async {
            await Postgres.unscopedSql(
              testSystem,
              r'INSERT INTO notes (id, body) VALUES (gen_random_uuid(), $1)',
              ['undone'],
            );
            throw StateError('abort');
          }),
          throwsStateError,
        );
        final rows = await Postgres.transaction(
          () => Postgres.unscopedSql(
            testSystem,
            r'INSERT INTO notes (id, body) VALUES (gen_random_uuid(), $1) '
            'RETURNING body',
            ['kept'],
          ),
        );
        expect(rows.single.get(const Column<String>('body')), 'kept');
        final bodies = await Postgres.unscopedSql(
          testSystem,
          'SELECT body FROM notes',
        );
        expect(
          [for (final row in bodies) row.get(const Column<String>('body'))],
          ['kept'],
        );
      },
    );

    test('a failure rolls everything back, success commits', () async {
      await expectLater(
        Postgres.transaction(() async {
          ok(await noteTable.insert(noteDraft('kept?')));
          throw StateError('abort');
        }),
        throwsStateError,
      );
      expect(await noteTable.all.get(), isEmpty);
      await Postgres.transaction(() async {
        ok(await noteTable.insert(noteDraft('kept')));
      });
      expect((await noteTable.all.get()).map((note) => note.body), ['kept']);
    });

    test('a transaction opened inside another rolls back with it', () async {
      await expectLater(
        Postgres.transaction(() async {
          await Postgres.transaction(() async {
            ok(await noteTable.insert(noteDraft('inner')));
          });
          throw StateError('abort');
        }),
        throwsStateError,
      );
      expect(await noteTable.all.get(), isEmpty);
    });

    test(
      'a write refused inside a transaction leaves it usable, and the rest '
      'commits',
      () async {
        ok(await noteTable.insert(noteDraft('taken')));
        final duplicate = await Postgres.transaction(() async {
          ok(await noteTable.insert(noteDraft('before')));
          final refused = await noteTable.insert(noteDraft('taken'));
          ok(await noteTable.insert(noteDraft('after')));
          return refused;
        });
        expect(refusalKind(duplicate), RefusalKind.conflict);
        expect(
          (await noteTable.all.order((o) => o.body).get()).map((n) => n.body),
          ['after', 'before', 'taken'],
          reason: 'only the refused write was undone',
        );
      },
    );

    test(
      'a transaction inside another rolls back alone when it throws',
      () async {
        await Postgres.transaction(() async {
          ok(await noteTable.insert(noteDraft('outer')));
          await expectLater(
            Postgres.transaction(() async {
              ok(await noteTable.insert(noteDraft('inner')));
              throw StateError('abort');
            }),
            throwsStateError,
          );
        });
        expect((await noteTable.all.get()).map((n) => n.body), ['outer']);
      },
    );

    test(
      'importAll and upsertAll inside a transaction write all or none',
      () async {
        final theirs = await asCaller(
          account(bob),
          () async => ok(await orderTable.insert(orderDraft())),
        );
        await asCaller(account(alice), () async {
          await Postgres.transaction(() async {
            ok(await orderTable.insert(orderDraft(status: 'kept')));
            expect(
              await orderTable.importAll([
                orderDraft(total: 1),
                orderDraft(total: 2),
                orderDraft(total: -1),
              ], batchSize: 2),
              isA<Rejected<int>>(),
              reason: 'a total below zero',
            );
            expect(
              refusalKind(
                await orderTable.upsertAll([
                  orderDraft(total: 3),
                  OrderDraft(id: theirs.id, status: 'taken', total: 4),
                ]),
              ),
              RefusalKind.denied,
              reason: 'the second order belongs to bob',
            );
          });
          expect(
            (await orderTable.all.get()).map((o) => o.status),
            ['kept'],
            reason: 'the refused import and upsert wrote nothing',
          );
        });
      },
    );

    test('a query left running after its transaction throws', () async {
      late Future<List<Note>> straggler;
      await Postgres.transaction(() async {
        straggler = Future<void>.delayed(
          const Duration(milliseconds: 20),
        ).then((_) => noteTable.all.get());
      });
      await expectLater(straggler, throwsStateError);
    });
  });

  group('after the commit', () {
    test(
      'runs a callback once the outermost transaction commits, once',
      () async {
        var calls = 0;
        void count() => calls++;
        await Postgres.transaction(() async {
          ok(await noteTable.insert(noteDraft('kept')));
          await Postgres.transaction(() async {
            ZoneTransaction.current!.whenCommitted(count);
          });
          ZoneTransaction.current!.whenCommitted(count);
          expect(calls, 0, reason: 'nothing is committed yet');
        });
        expect(calls, 1, reason: 'a callback registered twice runs once');
      },
    );

    test('never runs a callback of a transaction rolled back', () async {
      var calls = 0;
      await expectLater(
        Postgres.transaction(() async {
          ok(await noteTable.insert(noteDraft('undone')));
          ZoneTransaction.current!.whenCommitted(() => calls++);
          throw StateError('undo');
        }),
        throwsStateError,
      );
      expect(calls, 0);
    });
  });

  group('rolled back', () {
    test(
      'forgets every row a test wrote in a rolled back transaction',
      () async {
        final seen = await TestDatabase.rolledBack(
          () => asCaller(account(alice), () async {
            ok(await orderTable.insert(OrderDraft.sample()));
            return orderTable.all.count();
          }),
        );
        expect(seen, 1, reason: 'the body sees its own row');
        expect(
          await asCaller(account(alice), () => orderTable.all.count()),
          0,
          reason: 'nothing outlives the transaction',
        );
      },
    );
  });

  group('scope of each statement in a transaction', () {
    Future<String?> ownerSeenBy(RowScope scope) async {
      final result = await Postgres.execute(
        pg.Sql("SELECT current_setting('fiber.owner', true)"),
        const [],
        scope: scope,
      );
      return result.single[0] as String?;
    }

    test('statements of two scopes run at once each see their own', () async {
      final seen = await Postgres.transaction(
        () => Future.wait([
          for (var round = 0; round < 20; round++)
            ownerSeenBy(RowScope.owner(round.isEven ? alice : bob)),
        ]),
      );
      expect(seen, [
        for (var round = 0; round < 20; round++) round.isEven ? alice : bob,
      ], reason: 'each statement runs right after the settings of its scope');
    });

    test('a raw statement that changes a setting is not trusted', () async {
      final seen = await Postgres.transaction(() async {
        await Postgres.unscopedSql(
          testSystem,
          r"SELECT set_config('fiber.owner', $1, true)",
          [bob],
        );
        return ownerSeenBy(const RowScope.system());
      });
      expect(seen, '', reason: 'the scope is set again after raw SQL');
    });

    test('a statement of the same scope sees it unchanged', () async {
      final seen = await Postgres.transaction(() async {
        await ownerSeenBy(RowScope.owner(alice));
        return ownerSeenBy(RowScope.owner(alice));
      });
      expect(seen, alice);
    });
  });
}
