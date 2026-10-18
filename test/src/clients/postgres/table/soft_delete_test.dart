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

  group('soft delete', () {
    test(
      'carries the soft delete of a row to the rows that reference it, and back',
      () async {
        final team = TeamId(Identifier.next());
        ok(await teamTable.insert(TeamDraft(id: team)));
        Future<TeamMember> join(CustomerId who) => asCaller(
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
        await join(alice);
        final bobs = await join(bob);
        await asCaller(
          account(alice),
          () async => ok(
            await documentTable.insert(
              DocumentDraft(
                id: DocumentId(Identifier.next()),
                teamId: team,
                title: 'plan',
              ),
            ),
          ),
        );
        Future<int> documents(CustomerId who) =>
            asCaller(account(who), () => documentTable.all.count());
        expect(await documents(bob), 1);
        ok(
          await teamMemberTable
              .unscoped(testSystem)
              .where((o) => o.id.eq(bobs.id))
              .delete(),
        );
        expect(
          await documents(bob),
          0,
          reason: 'a membership marked deleted grants nothing',
        );
        ok(await teamTable.where((o) => o.id.eq(team)).delete());
        expect(await documents(alice), 0);
        expect(
          await teamMemberTable.unscoped(testSystem).all.count(),
          0,
          reason:
              "alice's membership is marked with the team, bob's already was",
        );
        ok(await teamTable.where((o) => o.id.eq(team)).restore());
        expect(await documents(alice), 1);
        expect(
          await teamMemberTable.unscoped(testSystem).all.count(),
          1,
          reason: "bob's membership, deleted on its own before, stays deleted",
        );
      },
    );

    test('verify names a soft cascade whose trigger is missing', () async {
      await Postgres.unscopedSql(
        testSystem,
        'DROP TRIGGER team_members_team_id_soft_delete ON teams',
      );
      await expectLater(
        Postgres.verify([teamMemberTable.schema]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            contains(
              'the soft delete of teams does not reach team_members: the '
              'trigger team_members_team_id_soft_delete is missing',
            ),
          ),
        ),
      );
      for (final cascade in teamMemberTable.schema.softCascades) {
        for (final statement in cascade.statements) {
          await Postgres.unscopedSql(testSystem, statement);
        }
      }
      await Postgres.verify([teamMemberTable.schema]);
    });

    test(
      'marks a row deleted, leaves it out, restores it, purges it',
      () async {
        final kept = TeamId(Identifier.next());
        final gone = TeamId(Identifier.next());
        ok(
          await teamTable.insertAll([TeamDraft(id: kept), TeamDraft(id: gone)]),
        );
        expect(ok(await teamTable.where((o) => o.id.eq(gone)).delete()), 1);
        expect(await teamTable.all.count(), 1);
        expect(await teamTable.find(gone), isNull);
        final marked = await teamTable
            .where((o) => o.id.eq(gone))
            .withDeleted()
            .one();
        expect(marked?.deletedAt, isNotNull);
        expect(
          ok(await teamTable.where((o) => o.id.eq(gone)).delete()),
          0,
          reason: 'a row deleted is not deleted twice',
        );
        expect(ok(await teamTable.all.entireTable().restore()), 1);
        expect(await teamTable.all.count(), 2);
        ok(await teamTable.where((o) => o.id.eq(gone)).delete());
        expect(
          ok(
            await teamTable.where((o) => o.id.eq(gone)).withDeleted().purge(),
          ),
          1,
        );
        expect(await teamTable.all.withDeleted().count(), 1);
      },
    );
  });
}
