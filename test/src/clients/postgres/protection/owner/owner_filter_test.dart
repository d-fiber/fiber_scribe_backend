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

import 'package:engine/services.dart';
import 'package:scribe/scribe.dart';
import 'package:scribe/src/clients/postgres/protection/owner/row_scope.dart';
import 'package:scribe/src/clients/postgres/retention/expiry_purge.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../../support/clients.dart';
import '../../models/gen/capabilities/database.dart';
import '../../models/shop.dart';
import '../../support/shop_database.dart';

void main() {
  useShopDatabase();

  group('owner filter', () {
    test('imports many rows in batches, all or none', () async {
      await asCaller(account(alice), () async {
        expect(
          ok(
            await orderTable.importAll([
              for (var i = 0; i < 2500; i++) orderDraft(total: i),
            ]),
          ),
          2500,
        );
        expect(await orderTable.all.count(), 2500);
        final refused = await orderTable.importAll([
          for (var i = 0; i < 1200; i++) orderDraft(total: i),
          orderDraft(total: -1),
        ], batchSize: 500);
        expect(refused, isA<Rejected<int>>(), reason: 'a total below zero');
        expect(
          await orderTable.all.count(),
          2500,
          reason: 'the batches written before the refusal were undone',
        );
      });
    });

    test('answers the rows an update or a delete wrote', () async {
      await asCaller(account(alice), () async {
        ok(await orderTable.insert(orderDraft(total: 1, status: 'paid')));
        ok(await orderTable.insert(orderDraft(total: 2)));
        final shipped = ok(
          await orderTable
              .where((o) => o.status.eq('paid'))
              .updateReturning((o) => o.status('shipped')),
        );
        expect(
          [for (final o in shipped) (o.total, o.status)],
          [
            (1, 'shipped'),
          ],
        );
        final removed = ok(
          await orderTable.where((o) => o.total.gt(1)).deleteReturning(),
        );
        expect([for (final o in removed) o.total], [2]);
        expect(await orderTable.all.count(), 1);
      });
      final team = TeamId(Identifier.next());
      ok(await teamTable.insert(TeamDraft(id: team)));
      final marked = ok(
        await teamTable.where((o) => o.id.eq(team)).deleteReturning(),
      );
      expect(
        marked.single.deletedAt,
        isNotNull,
        reason: 'a soft delete answers the row as marked',
      );
    });

    test(
      "exports every row an account owns, decrypted, and no one else's",
      () async {
        await asCaller(account(alice), () async {
          final order = ok(
            await orderTable.insert(
              OrderDraft(
                id: OrderId(Identifier.next()),
                status: 'mine',
                total: 1,
                apiToken: 'sk_alice',
              ),
            ),
          );
          ok(
            await orderLineTable.insert(
              OrderLineDraft(
                id: OrderLineId(Identifier.next()),
                orderId: order.id,
                quantity: 2,
              ),
            ),
          );
        });
        await asCaller(account(bob), () => orderTable.insert(orderDraft()));
        final exported = await Postgres.exportOwner(
          testSystem,
          alice,
        ).toList();
        expect(
          [for (final (table, _) in exported) table],
          ['orders', 'order_lines'],
        );
        final (_, order) = exported.first;
        expect((order['status'], order['api_token']), ('mine', 'sk_alice'));
      },
    );

    test(
      'exports every row of a composite key past the first page of a thousand',
      () async {
        await Postgres.unscopedSql(
          testSystem,
          'INSERT INTO articles (id, owner_id, title) '
          r"SELECT gen_random_uuid(), $1::uuid, 'a' FROM generate_series(1, 1001)",
          [alice],
        );
        await Postgres.unscopedSql(
          testSystem,
          'INSERT INTO favorites (customer_id, article_id, label) '
          r"SELECT $1::uuid, id, 'fav' FROM articles",
          [alice],
        );
        final exported = await Postgres.exportOwner(
          testSystem,
          alice,
        ).toList();
        expect(
          [
            for (final (table, _) in exported)
              if (table == 'favorites') table,
          ],
          hasLength(1001),
          reason: 'the favorites share their first key column, the owner',
        );
      },
    );

    test('journals each step past the owner filter, with its origin', () async {
      final journal = LogRecorder();
      Logger.configure(sink: journal.call, format: LogFormat.json);
      addTearDown(() => Logger.configure(sink: LogRecorder().call));
      await asCaller(account(alice), () => orderTable.all.count());
      expect(journal.entries, isEmpty, reason: 'a filtered read is not one');
      await orderTable.unscoped(testSystem).all.count();
      await Postgres.unscopedSql(testSystem, 'SELECT 1');
      final bypasses = [
        for (final entry in journal.entries)
          if (entry['message'] == 'owner filter bypassed') entry,
      ];
      expect(bypasses, hasLength(2));
      expect(
        (
          bypasses.first['origin'],
          bypasses.first['table'],
          bypasses.first['verb'],
        ),
        ('tests', 'orders', 'SELECT'),
      );
      expect(bypasses.last.containsKey('table'), isFalse);
    });

    test(
      'stores an encrypted column unreadable, and reads it back as written',
      () async {
        final order = await asCaller(
          account(alice),
          () async => ok(
            await orderTable.insert(
              OrderDraft(
                id: OrderId(Identifier.next()),
                status: 'new',
                total: 1,
                apiToken: 'sk_live_123',
              ),
            ),
          ),
        );
        expect(order.apiToken, 'sk_live_123');
        final stored = (await Postgres.unscopedSql(
          testSystem,
          r'SELECT api_token FROM orders WHERE id = $1',
          [order.id],
        )).single.get(const Column<String>('api_token'));
        expect(stored, startsWith('fiber1.k1.'));
        expect(stored, isNot(contains('sk_live_123')));
        ColumnKeys.use(
          'k2:${base64.encode(List.filled(32, 9))},'
          'k1:${base64.encode(List.filled(32, 7))}',
        );
        expect(
          (await orderTable.unscoped(testSystem).find(order.id))?.apiToken,
          'sk_live_123',
          reason: 'an older key still decrypts after a rotation',
        );
        ColumnKeys.use('k1:${base64.encode(List.filled(32, 7))}');
        await Postgres.unscopedSql(
          testSystem,
          r"UPDATE orders SET api_token = left(api_token, -2) || 'AA' WHERE id = $1",
          [order.id],
        );
        await expectLater(
          orderTable.unscoped(testSystem).find(order.id),
          throwsStateError,
          reason: 'an altered value does not decrypt',
        );
        await Postgres.unscopedSql(
          testSystem,
          r"UPDATE orders SET api_token = 'sk_planted' WHERE id = $1",
          [order.id],
        );
        await expectLater(
          orderTable.unscoped(testSystem).find(order.id),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              isNot(contains('sk_planted')),
            ),
          ),
          reason: 'a plain value written into the database is not taken in',
        );
        ColumnKeys.reset();
        await expectLater(
          Postgres.verify([orderTable.schema]),
          throwsA(
            isA<SchemaMismatchError>().having(
              (error) => error.message,
              'message',
              contains(
                'orders.api_token is encrypted, and DATABASE_ENCRYPTION_KEYS '
                'is not set',
              ),
            ),
          ),
        );
        ColumnKeys.use('k1:${base64.encode(List.filled(32, 7))}');
      },
    );

    test(
      'shares a row with the members of its group, in the code and in the database',
      () async {
        final ours = TeamId(Identifier.next());
        final theirs = TeamId(Identifier.next());
        ok(
          await teamTable.insertAll([
            TeamDraft(id: ours),
            TeamDraft(id: theirs),
          ]),
        );
        Future<void> join(CustomerId who, TeamId team) => asCaller(
          account(who),
          () async => ok(
            await teamMemberTable.insert(
              TeamMemberDraft(
                id: TeamMemberId(Identifier.next()),
                teamId: team,
              ),
            ),
          ),
        );
        Future<WriteResult<Document>> write(
          CustomerId who,
          TeamId team,
          String title,
        ) => asCaller(
          account(who),
          () => documentTable.insert(
            DocumentDraft(
              id: DocumentId(Identifier.next()),
              teamId: team,
              title: title,
            ),
          ),
        );
        Future<List<String>> titles(CustomerId who) => asCaller(
          account(who),
          () async => [
            for (final document
                in await documentTable.all.order((o) => o.title).get())
              document.title,
          ],
        );
        await join(alice, ours);
        await join(bob, theirs);
        ok(await write(alice, ours, 'plan'));
        ok(await write(bob, theirs, 'secret'));
        expect(
          refusalKind(await write(alice, theirs, 'intrusion')),
          RefusalKind.denied,
          reason: 'alice is not a member of their team',
        );
        expect(await titles(alice), ['plan']);
        expect(await titles(bob), ['secret']);
        expect(
          await asCaller(
            account(alice),
            () => documentTable.all.entireTable().delete(),
          ),
          isA<Written<int>>().having((ok) => ok.value, 'deleted', 1),
          reason: 'a write over every row stays in the groups of the caller',
        );
        await join(bob, ours);
        ok(await write(alice, ours, 'plan again'));
        expect(await titles(bob), ['plan again', 'secret']);
        final count = await Postgres.execute(
          'SELECT count(*) FROM documents WHERE deleted_at IS NULL',
          const [],
          scope: RowScope.owner(alice),
        );
        expect(count.single[0], 1, reason: 'the database holds the same rule');
      },
    );

    test('an owner deleted takes its rows with it', () async {
      await asCaller(account(alice), () => orderTable.insert(orderDraft()));
      ok(await customerTable.where((o) => o.id.eq(alice)).delete());
      expect(await orderTable.unscoped(testSystem).all.count(), 0);
    });

    test(
      'drafts the migration that brings the database to the models',
      () async {
        await Postgres.unscopedSql(
          testSystem,
          'ALTER TABLE orders DROP COLUMN api_token',
        );
        final draft = MigrationDraft.of(
          await Postgres.differences([orderTable.schema]),
        );
        expect(draft.sql.join('\n'), contains('ADD COLUMN "api_token" text'));
        for (final sql in draft.sql) {
          for (final statement in sql.split(RegExp(r';\s*\n'))) {
            if (statement.trim().isEmpty) continue;
            await Postgres.unscopedSql(
              testSystem,
              statement.trim().replaceFirst(RegExp(r';$'), ''),
            );
          }
        }
        await Postgres.verify([orderTable.schema]);
      },
    );

    test(
      'verify names a composite or partial index the database lacks',
      () async {
        await Postgres.unscopedSql(testSystem, 'DROP INDEX orders_note');
        await Postgres.unscopedSql(
          testSystem,
          'DROP INDEX orders_by_date',
        );
        await Postgres.unscopedSql(
          testSystem,
          'CREATE INDEX orders_by_date ON orders (owner_id, created_at)',
        );
        await expectLater(
          Postgres.verify([orderTable.schema]),
          throwsA(
            isA<SchemaMismatchError>().having(
              (error) => error.message,
              'message',
              allOf(
                contains(
                  'orders lacks the index btree (owner_id, created_at DESC) '
                  'of the model',
                ),
                contains(
                  'UNIQUE btree (owner_id, note) WHERE (note IS NOT NULL) of '
                  'the model, so the reads it serves scan the table, and '
                  'nothing keeps its values unique',
                ),
                contains(
                  'CREATE UNIQUE INDEX "orders_owner_id_note" ON "orders" '
                  '("owner_id", "note") WHERE "note" IS NOT NULL;',
                ),
              ),
            ),
          ),
        );
        await Postgres.unscopedSql(
          testSystem,
          'DROP INDEX orders_by_date',
        );
        for (final index in orderTable.schema.indexes) {
          await Postgres.unscopedSql(
            testSystem,
            index.createSql('orders'),
          );
        }
        await Postgres.verify([orderTable.schema]);
      },
    );

    test('verify names a column declared indexed that leads none', () async {
      await Postgres.unscopedSql(testSystem, 'DROP INDEX orders_status');
      await expectLater(
        Postgres.verify([orderTable.schema]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            contains(
              'orders.status is declared indexed and leads no index',
            ),
          ),
        ),
      );
      await Postgres.unscopedSql(
        testSystem,
        orderTable.schema.ownerIndexSql('status'),
      );
    });

    test('gives the rows of an owner to another, and only its own', () async {
      final mine = await asCaller(
        account(alice),
        () async => ok(await orderTable.insert(orderDraft(total: 7))),
      );
      final bobs = await asCaller(
        account(bob),
        () async => ok(await orderTable.insert(orderDraft(total: 8))),
      );
      expect(
        ok(
          await asCaller(
            account(alice),
            () => orderTable
                .where((o) => o.id.eq(bobs.id))
                .transferTo(alice, testSystem),
          ),
        ),
        0,
        reason: "alice cannot take bob's order",
      );
      expect(
        ok(
          await asCaller(
            account(alice),
            () => orderTable
                .where((o) => o.id.eq(mine.id))
                .transferTo(bob, testSystem),
          ),
        ),
        1,
      );
      expect(
        await asCaller(
          account(bob),
          () => orderTable.where((o) => o.id.eq(mine.id)).count(),
        ),
        1,
        reason: 'bob owns it now',
      );
      expect(
        await asCaller(
          account(alice),
          () => orderTable.where((o) => o.id.eq(mine.id)).count(),
        ),
        0,
      );
      expect(
        refusalKind(
          await orderTable
              .unscoped(testSystem)
              .where((o) => o.id.eq(mine.id))
              .transferTo(CustomerId(Identifier.next()), testSystem),
        ),
        RefusalKind.conflict,
        reason: 'the new owner must be an account',
      );
    });

    test(
      'writes the history of an audited row, by whom, before and after',
      () async {
        final order = await asCaller(account(alice), () async {
          final order = ok(await orderTable.insert(orderDraft(total: 3)));
          final row = orderTable.where((o) => o.id.eq(order.id));
          ok(await row.update((o) => o.status('paid')));
          ok(await row.update((o) => o.status('paid')));
          ok(await row.update((o) => o.apiToken('hidden')));
          return order;
        });
        ok(
          await orderTable
              .unscoped(testSystem)
              .where((o) => o.id.eq(order.id))
              .delete(),
        );
        final history = await orderTable.history(order.id, testSystem);
        expect(
          [for (final entry in history) entry.operation],
          [
            AuditOperation.delete,
            AuditOperation.update,
            AuditOperation.update,
            AuditOperation.insert,
          ],
          reason: 'newest first; an update that changes nothing writes nothing',
        );
        expect(history.last.actor, alice);
        expect(history.last.before, isNull);
        expect(history.last.after!['total'], 3);
        expect(history[2].before!['status'], 'new');
        expect(history[2].after!['status'], 'paid');
        expect(
          history.first.before!['api_token'],
          startsWith('fiber1.'),
          reason: 'an encrypted column stays encrypted in the history',
        );
        expect((history.first.actor, history.first.bySystem), (null, true));
        expect(history.first.after, isNull);
      },
    );

    test('answers the last changes of a row, newest first, up to the '
        'limit', () async {
      final order = await asCaller(account(alice), () async {
        final order = ok(await orderTable.insert(orderDraft(total: 1)));
        final row = orderTable.where((o) => o.id.eq(order.id));
        for (final status in ['paid', 'shipped', 'delivered']) {
          ok(await row.update((o) => o.status(status)));
        }
        return order;
      });

      final history = await DatabaseCapability.history(
        testSystem,
        orderTable.schema.name,
        order.id,
        limit: 2,
      );

      expect(
        [for (final entry in history) entry.after!['status']],
        ['delivered', 'shipped'],
        reason: 'the limit keeps the newest changes, not the first ones',
      );
    });

    test(
      'writes the actor of an audited table without row-level security',
      () async {
        final auditedNotes =
            TableClient<Note, NoteId, NoteWhere, NoteUpdate, NoteDraft>(
              TableSchema(
                'notes',
                noteTable.schema.columns,
                version: 'version',
                changedAt: 'changed_at',
                audited: true,
              ),
              read: noteTable.read,
              write: noteTable.write,
              columns: noteTable.columns,
              updates: noteTable.updates,
            );
        await Postgres.unscopedSql(
          testSystem,
          auditedNotes.schema.auditSql,
        );
        addTearDown(
          () => Postgres.unscopedSql(
            testSystem,
            'DROP TRIGGER ${auditedNotes.schema.auditTrigger} ON notes',
          ),
        );
        final id = NoteId(Identifier.next());
        await asCaller(account(alice), () async {
          ok(await auditedNotes.insert(NoteDraft(id: id, body: 'first')));
          await Postgres.transaction(() async {
            ok(
              await auditedNotes
                  .where((o) => o.id.eq(id))
                  .update((o) => o.body('second')),
            );
          });
        });
        ok(
          await auditedNotes
              .unscoped(testSystem)
              .where((o) => o.id.eq(id))
              .update((o) => o.body('third')),
        );
        final history = await Postgres.history(testSystem, 'notes', id);
        expect(
          [for (final entry in history) (entry.actor, entry.bySystem)],
          [(null, true), (alice, false), (alice, false)],
          reason: 'each change names who made it, in a transaction or not',
        );
      },
    );

    test('removes the rows and the history past their retention', () async {
      final old = TeamId(Identifier.next());
      final recent = TeamId(Identifier.next());
      ok(
        await teamTable.insertAll([TeamDraft(id: old), TeamDraft(id: recent)]),
      );
      ok(await teamTable.where((o) => o.id.isIn([old, recent])).delete());
      await Postgres.unscopedSql(
        testSystem,
        r"UPDATE teams SET deleted_at = now() - interval '40 days' WHERE id = $1",
        [old],
      );
      final order = await asCaller(
        account(alice),
        () async => ok(await orderTable.insert(orderDraft())),
      );
      await Postgres.unscopedSql(
        testSystem,
        "UPDATE __audit__ SET at = now() - interval '400 days'",
      );
      final removed = await Postgres.purgeExpired(
        testSystem,
        batchSize: 1,
      );
      expect(removed['teams'], 1, reason: 'the team deleted 40 days ago');
      expect(removed['__audit__:orders'], greaterThanOrEqualTo(1));
      expect(
        await teamTable.all.withDeleted().count(),
        1,
        reason: 'the team deleted today stays',
      );
      expect(await orderTable.history(order.id, testSystem), isEmpty);
    });

    test(
      'removes the history of one table through its index on the table and '
      'the time',
      () async {
        final plan = await Postgres.transaction(() async {
          await Postgres.unscopedSql(
            testSystem,
            'SET LOCAL enable_seqscan = off',
          );
          return Postgres.unscopedSql(
            testSystem,
            'EXPLAIN $historyPurgeSql',
            [86400, 1000, 'orders'],
          );
        });
        final text = [
          for (final row in plan) row.get(const Column<String>('QUERY PLAN')),
        ].join('\n');
        expect(text, contains('__audit_table_at__'), reason: text);
        expect(
          text,
          isNot(contains('__audit___pkey on __audit__ __audit___1')),
          reason: text,
        );
      },
    );

    test('verify names an audited table whose trigger is missing', () async {
      await Postgres.unscopedSql(
        testSystem,
        'DROP TRIGGER orders_audit ON orders',
      );
      await expectLater(
        Postgres.verify([orderTable.schema]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            contains(
              'orders is audited, and the trigger orders_audit is missing',
            ),
          ),
        ),
      );
      await Postgres.unscopedSql(testSystem, orderTable.schema.auditSql);
      await Postgres.verify([orderTable.schema]);
    });

    test('verify names a reference that leads no index', () async {
      await Postgres.unscopedSql(testSystem, 'DROP INDEX notes_order_id');
      await expectLater(
        Postgres.verify([noteTable.schema]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            contains(
              'notes.order_id references orders, which include and a cascade '
              'read by, and leads no index',
            ),
          ),
        ),
      );
      await Postgres.unscopedSql(
        testSystem,
        noteTable.schema.ownerIndexSql('order_id'),
      );
    });

    test('verify names the expiry column that leads no index', () async {
      await Postgres.unscopedSql(testSystem, 'DROP INDEX teams_deleted_at');
      await expectLater(
        Postgres.verify([teamTable.schema]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            allOf(
              contains(
                'teams.deleted_at is the column its rows expire from, which '
                'purgeExpired deletes by, and leads no index',
              ),
              contains(
                'CREATE INDEX "teams_deleted_at" ON "teams" ("deleted_at") '
                'WHERE "deleted_at" IS NOT NULL;',
              ),
            ),
          ),
        ),
      );
      await Postgres.unscopedSql(
        testSystem,
        teamTable.schema.ownerIndexSql('deleted_at'),
      );
      await Postgres.verify([teamTable.schema]);
    });

    test('finds the expired rows through the index of their column', () async {
      final plan = await Postgres.transaction(() async {
        await Postgres.execute(
          'SET LOCAL enable_seqscan = off',
          const [],
          scope: const RowScope.system(),
        );
        final rows = await Postgres.execute(
          'EXPLAIN SELECT ctid FROM teams '
          "WHERE deleted_at < now() - interval '30 days' LIMIT 1000",
          const [],
          scope: const RowScope.system(),
        );
        return [for (final row in rows) row[0]! as String].join('\n');
      });
      expect(plan, contains('teams_deleted_at'), reason: plan);
    });

    test(
      'lets every member read a shared row, and only a writing role write it',
      () async {
        final team = TeamId(Identifier.next());
        ok(await teamTable.insert(TeamDraft(id: team)));
        Future<void> join(CustomerId who, TeamRole role) => asCaller(
          account(who),
          () async => ok(
            await teamMemberTable.insert(
              TeamMemberDraft(
                id: TeamMemberId(Identifier.next()),
                teamId: team,
                role: role,
              ),
            ),
          ),
        );
        await join(alice, TeamRole.editor);
        await join(bob, TeamRole.viewer);
        DocumentDraft draft(String title) => DocumentDraft(
          id: DocumentId(Identifier.next()),
          teamId: team,
          title: title,
        );
        final plan = ok(
          await asCaller(
            account(alice),
            () => documentTable.insert(draft('plan')),
          ),
        );
        expect(
          await asCaller(account(bob), () => documentTable.all.count()),
          1,
          reason: 'a viewer reads',
        );
        expect(
          refusalKind(
            await asCaller(
              account(bob),
              () => documentTable.insert(draft('no')),
            ),
          ),
          RefusalKind.denied,
          reason: 'a viewer inserts nothing',
        );
        expect(
          await asCaller(
            account(bob),
            () => documentTable
                .where((o) => o.id.eq(plan.id))
                .update((o) => o.title('changed')),
          ),
          isA<Written<int>>().having((ok) => ok.value, 'updated', 0),
          reason: 'a viewer updates nothing',
        );
        await Postgres.unscopedSql(
          testSystem,
          'ALTER TABLE documents NO FORCE ROW LEVEL SECURITY',
        );
        final unguarded = await asCaller(
          account(bob),
          () => documentTable
              .where((o) => o.id.eq(plan.id))
              .update((o) => o.title('changed')),
        );
        await Postgres.unscopedSql(
          testSystem,
          'ALTER TABLE documents FORCE ROW LEVEL SECURITY',
        );
        expect(
          unguarded,
          isA<Written<int>>().having((ok) => ok.value, 'updated', 0),
          reason: 'the filter of the code keeps a viewer from writing alone',
        );
        final rows = await Postgres.execute(
          'UPDATE documents SET title = title',
          const [],
          scope: RowScope.owner(bob),
        );
        expect(
          rows.affectedRows,
          0,
          reason: 'the database keeps a viewer from writing too',
        );
        expect(
          ok(
            await asCaller(
              account(alice),
              () => documentTable
                  .where((o) => o.id.eq(plan.id))
                  .update((o) => o.title('changed')),
            ),
          ),
          1,
        );
      },
    );

    test('verify names an owner column that leads no index', () async {
      await Postgres.unscopedSql(
        testSystem,
        'DROP INDEX order_lines_owner_id',
      );
      await expectLater(
        Postgres.verify([orderLineTable.schema]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            contains(
              'order_lines.owner_id holds the owner of each row and leads no '
              'index, so every read filtered on it scans the table:\n'
              'CREATE INDEX "order_lines_owner_id" ON "order_lines" '
              '("owner_id");',
            ),
          ),
        ),
      );
      await Postgres.unscopedSql(
        testSystem,
        orderLineTable.schema.ownerIndexSql('owner_id'),
      );
    });

    test(
      'the database itself keeps a statement the filter misses to its owner',
      () async {
        await asCaller(account(alice), () => orderTable.insert(orderDraft()));
        await asCaller(account(bob), () => orderTable.insert(orderDraft()));
        Future<int> countAs(RowScope scope) async =>
            (await Postgres.execute(
                  'SELECT count(*) FROM orders',
                  const [],
                  scope: scope,
                )).single[0]!
                as int;
        expect(await countAs(RowScope.owner(alice)), 1);
        expect(await countAs(const RowScope.nobody()), 0);
        expect(await countAs(const RowScope.system()), 2);
        await expectLater(
          Postgres.execute(
            'INSERT INTO orders (id, owner_id, status, total) '
            r"VALUES (gen_random_uuid(), $1, 'stolen', 0)",
            [bob],
            types: const [PostgresTypes.text],
            scope: RowScope.owner(alice),
          ),
          throwsA(isA<PostgresServerError>()),
          reason: 'a row written for someone else breaks the policy',
        );
      },
    );

    test(
      "verify names a row-level security that is not the model's",
      () async {
        await Postgres.unscopedSql(
          testSystem,
          'ALTER TABLE orders NO FORCE ROW LEVEL SECURITY',
        );
        await Postgres.unscopedSql(
          testSystem,
          'DROP POLICY owner_scope ON order_lines',
        );
        await expectLater(
          Postgres.verify([orderTable.schema, orderLineTable.schema]),
          throwsA(
            isA<SchemaMismatchError>().having(
              (error) => error.message,
              'message',
              allOf(
                contains(
                  'orders keeps its rows from some callers, and its '
                  'row-level security is not enabled and forced',
                ),
                contains(
                  'order_lines keeps its rows from some callers, and its '
                  'row-level security is not the policies of the model',
                ),
              ),
            ),
          ),
        );
        await Postgres.unscopedSql(
          testSystem,
          'ALTER TABLE orders FORCE ROW LEVEL SECURITY',
        );
        await Postgres.unscopedSql(
          testSystem,
          orderLineTable.schema.rowSecuritySql().split('\n').last,
        );
        await Postgres.verify([orderTable.schema, orderLineTable.schema]);
      },
    );

    test(
      'an insert fills the owner with the caller and reads back typed',
      () async {
        final stored = await asCaller(account(alice), () async {
          final created = ok(await orderTable.insert(orderDraft(total: 250)));
          return orderTable.find(created.id);
        });
        expect(stored?.ownerId, alice);
        expect(stored?.total, 250);
      },
    );

    test('a caller reaches only its own rows, anonymous none', () async {
      await asCaller(account(alice), () => orderTable.insert(orderDraft()));
      await asCaller(account(bob), () => orderTable.insert(orderDraft()));
      expect(
        await asCaller(account(alice), () => orderTable.all.get()),
        hasLength(1),
      );
      expect(
        await asCaller(Caller.anonymous, () => orderTable.all.get()),
        isEmpty,
      );
      expect(await orderTable.unscoped(testSystem).all.get(), hasLength(2));
    });

    test('an owned table refuses to be read outside a request', () {
      expect(() => orderTable.all.get(), throwsA(isA<UnscopedAccessError>()));
    });

    test('an insert that names another owner is denied', () async {
      final result = await asCaller(
        account(alice),
        () => orderTable.insert(orderDraft(ownerId: bob)),
      );
      expect(refusalKind(result), RefusalKind.denied);
      expect(await orderTable.unscoped(testSystem).all.get(), isEmpty);
    });

    test('an update and a delete touch only the caller rows', () async {
      await asCaller(account(alice), () => orderTable.insert(orderDraft()));
      await asCaller(account(bob), () => orderTable.insert(orderDraft()));
      final updated = await asCaller(
        account(alice),
        () => orderTable.all.entireTable().update((o) => o.status('paid')),
      );
      expect(ok(updated), 1);
      final deleted = await asCaller(
        account(bob),
        () => orderTable.all.entireTable().delete(),
      );
      expect(ok(deleted), 1);
      final left = await orderTable.unscoped(testSystem).all.get();
      expect(left.single.status, 'paid');
    });

    test('an upsert cannot take over a row of someone else', () async {
      final bobs = await asCaller(
        account(bob),
        () async => ok(await orderTable.insert(orderDraft(status: 'bob'))),
      );
      final takeover = await asCaller(
        account(alice),
        () => orderTable.upsert(
          OrderDraft(id: bobs.id, status: 'stolen', total: 0),
        ),
      );
      expect(refusalKind(takeover), RefusalKind.denied);
      final row = await orderTable.unscoped(testSystem).find(bobs.id);
      expect(row?.status, 'bob');
      expect(row?.ownerId, bob);
    });

    test('an upsert updates the caller own row', () async {
      await asCaller(account(alice), () async {
        final mine = ok(await orderTable.insert(orderDraft()));
        final updated = await orderTable.upsert(
          OrderDraft(id: mine.id, status: 'paid', total: mine.total),
        );
        expect(ok(updated).status, 'paid');
      });
    });
  });
}
