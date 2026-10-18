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
import 'package:scribe/src/clients/postgres/protection/owner/row_scope.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../../support/clients.dart';
import '../../models/gen/capabilities/database.dart';
import '../../support/shop_database.dart';

void main() {
  useShopDatabase();

  group('policies', () {
    AuthenticatedCaller role(String id, String role) =>
        AuthenticatedCaller(id: id, role: role);

    Future<(Article, Article)> write() => asCaller(account(alice), () async {
      final draft = ok(
        await articleTable.insert(
          ArticleDraft(id: ArticleId(Identifier.next()), title: 'draft'),
        ),
      );
      final public = ok(
        await articleTable.insert(
          ArticleDraft(
            id: ArticleId(Identifier.next()),
            title: 'public',
            published: true,
          ),
        ),
      );
      return (draft, public);
    });

    test(
      'lets anyone read the rows a read policy grants, and no more',
      () async {
        final (draft, public) = await write();
        Future<List<String>> titles(Caller caller) => asCaller(
          caller,
          () async => [
            for (final article
                in await articleTable.all.order((o) => o.title).get())
              article.title,
          ],
        );
        expect(await titles(account(alice)), ['draft', 'public']);
        expect(await titles(account(bob)), ['public']);
        expect(await titles(Caller.anonymous), ['public']);
        expect(
          await asCaller(
            account(bob),
            () => articleTable.where((o) => o.id.eq(draft.id)).count(),
          ),
          0,
        );
        final edit = await asCaller(
          account(bob),
          () => articleTable
              .where((o) => o.id.eq(public.id))
              .update((o) => o.title('taken')),
        );
        expect(
          edit,
          isA<Written<int>>().having((ok) => ok.value, 'rows', 0),
          reason: 'a read policy grants no write',
        );
        expect(
          await asCaller(
            account(bob),
            () => articleTable.insert(
              ArticleDraft(
                id: ArticleId(Identifier.next()),
                ownerId: alice,
                title: 'forged',
              ),
            ),
          ),
          isA<Rejected<Article>>(),
          reason: 'a row named for someone else stays refused without a grant',
        );
      },
    );

    test('hides a column from the callers who may not read it', () async {
      final (_, public) = await write();
      ok(
        await articleTable
            .unscoped(testSystem)
            .where((o) => o.id.eq(public.id))
            .update((o) => o.note('internal')),
      );
      Future<String?> noteAs(Caller caller) => asCaller(
        caller,
        () async =>
            (await articleTable.where((o) => o.id.eq(public.id)).one())!.note,
      );
      expect(await noteAs(account(alice)), 'internal', reason: 'the owner');
      expect(await noteAs(role(bob, 'editor')), 'internal');
      expect(await noteAs(account(bob)), isNull);
      expect(await noteAs(Caller.anonymous), isNull);
      expect(
        (await articleTable
                .unscoped(testSystem)
                .where((o) => o.id.eq(public.id))
                .one())!
            .note,
        'internal',
      );
      final returned = await asCaller(
        account(bob),
        () => articleTable.insert(
          ArticleDraft(
            id: ArticleId(Identifier.next()),
            title: 'mine',
            note: 'my own',
          ),
        ),
      );
      expect(ok(returned).note, 'my own', reason: 'bob owns what he writes');
    });

    test(
      'finds an encrypted column by its blind index, and keeps it unique',
      () async {
        await asCaller(account(alice), () async {
          ArticleDraft draft(String code) => ArticleDraft(
            id: ArticleId(Identifier.next()),
            title: code,
            code: code,
          );
          final first = ok(await articleTable.insert(draft('A-1')));
          expect(first.code, 'A-1');
          final found = await articleTable.where((o) => o.code.eq('A-1')).one();
          expect(found?.id, first.id);
          expect(await articleTable.where((o) => o.code.eq('a-1')).count(), 0);
          expect(
            refusalKind(await articleTable.insert(draft('A-1'))),
            RefusalKind.conflict,
            reason: 'the index keeps the encrypted column unique',
          );
          ok(
            await articleTable
                .where((o) => o.id.eq(first.id))
                .update((o) => o.code('B-2')),
          );
          expect(await articleTable.where((o) => o.code.eq('A-1')).count(), 0);
          expect(
            await articleTable
                .where((o) => o.code.isIn(['B-2', 'C-3']))
                .count(),
            1,
          );
        });
        final stored = await Postgres.unscopedSql(
          testSystem,
          'SELECT code, code_hash FROM articles WHERE code IS NOT NULL',
        );
        final row = stored.single;
        expect(row.get(const Column<String>('code')), startsWith('fiber1.'));
        expect(
          row.get(const Column<String>('code_hash')),
          pgBlindIndex('B-2', 'articles.code'),
        );
      },
    );

    test('lets a role write every row a write policy grants', () async {
      final (draft, _) = await write();
      final editor = role(bob, 'editor');
      expect(
        ok(
          await asCaller(
            editor,
            () => articleTable
                .where((o) => o.id.eq(draft.id))
                .update((o) => o.title('edited')),
          ),
        ),
        1,
      );
      final forAlice = ok(
        await asCaller(
          editor,
          () => articleTable.insert(
            ArticleDraft(
              id: ArticleId(Identifier.next()),
              ownerId: alice,
              title: 'for alice',
            ),
          ),
        ),
      );
      expect(forAlice.ownerId, alice);
      expect(
        await asCaller(editor, () => articleTable.all.count()),
        3,
        reason: 'a write grant reads the rows it writes',
      );
    });

    test(
      'keeps a table with no owner to the callers its policies grant',
      () async {
        final notice = AnnouncementDraft(
          id: AnnouncementId(Identifier.next()),
          body: 'maintenance',
        );
        expect(
          await asCaller(
            account(alice),
            () => announcementTable.insert(notice),
          ),
          isA<Rejected<Announcement>>(),
          reason: 'a signed-in caller only reads',
        );
        ok(
          await asCaller(
            role(bob, 'admin'),
            () => announcementTable.insert(notice),
          ),
        );
        expect(
          await asCaller(account(alice), () => announcementTable.all.count()),
          1,
        );
        expect(
          await asCaller(Caller.anonymous, () => announcementTable.all.count()),
          0,
        );
        expect(
          () => announcementTable.all.count(),
          throwsA(isA<UnscopedAccessError>()),
        );
        expect(await announcementTable.unscoped(testSystem).all.count(), 1);
      },
    );

    test(
      'holds the same grants in the row-level security of Postgres',
      () async {
        await write();
        Future<int> countAs(RowScope scope) async {
          final rows = await Postgres.execute(
            pg.Sql('SELECT count(*)::int FROM articles'),
            const [],
            scope: scope,
          );
          return rows.single[0]! as int;
        }

        expect(await countAs(RowScope.owner(alice)), 2);
        expect(await countAs(RowScope.owner(bob)), 1);
        expect(await countAs(const RowScope.nobody()), 1);
        expect(await countAs(RowScope.owner(bob, role: 'editor')), 2);
      },
    );

    test(
      'reads the memberships of a shared table through their index',
      () async {
        final plan = await Postgres.transaction(() async {
          await Postgres.execute(
            pg.Sql('SET LOCAL enable_seqscan = off'),
            const [],
            scope: RowScope.owner(alice),
          );
          final rows = await Postgres.execute(
            pg.Sql('EXPLAIN SELECT * FROM documents'),
            const [],
            scope: RowScope.owner(alice),
          );
          return [for (final row in rows) row[0]! as String].join('\n');
        });
        expect(plan, contains('team_members'), reason: plan);
        expect(plan, isNot(contains('Seq Scan on team_members')), reason: plan);
      },
    );

    test('verify accepts policies that compare the owner as text, with a '
        'warning that gives the policies of the model', () async {
      final recorder = LogRecorder();
      Logger.configure(sink: recorder.call);
      const textCondition =
          "current_setting('fiber.scope', true) = 'system' OR "
          "\"owner_id\"::text = current_setting('fiber.owner', true)";
      Future<void> replacePolicy(String create) async {
        await Postgres.unscopedSql(
          testSystem,
          'DROP POLICY owner_scope ON orders',
        );
        await Postgres.unscopedSql(testSystem, create);
      }

      await replacePolicy(
        'CREATE POLICY owner_scope ON orders USING ($textCondition) '
        'WITH CHECK ($textCondition)',
      );
      addTearDown(
        () => replacePolicy(
          orderTable.schema.rowSecuritySql().split('\n').last,
        ),
      );

      await Postgres.verify([orderTable.schema]);

      final model =
          'DROP POLICY "owner_scope" ON "orders";\n'
          '${orderTable.schema.rowSecuritySql()}';
      expect(
        [
          for (final entry in recorder.entries)
            if (entry['scope'] == 'database:verify') entry['sql'],
        ],
        [model],
        reason: 'the warning gives the policies of the model',
      );
    });

    test('verify names a policy the database lacks', () async {
      await Postgres.unscopedSql(
        testSystem,
        'DROP POLICY grant_2 ON articles',
      );
      await expectLater(
        Postgres.verify([articleTable.schema]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            allOf(
              contains(
                'articles keeps its rows from some callers, and its row-level '
                'security is not the policies of the model',
              ),
              contains(
                'CREATE POLICY grant_2 ON "articles" USING '
                "(current_setting('fiber.role', true) = 'editor')",
              ),
            ),
          ),
        ),
      );
      await Postgres.unscopedSql(
        testSystem,
        articleTable.schema.policies[1].createSql('articles', 'grant_2'),
      );
      await Postgres.verify([articleTable.schema]);
    });
  });
}
