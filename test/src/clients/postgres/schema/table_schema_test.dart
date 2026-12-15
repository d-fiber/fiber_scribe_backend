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
import 'package:test/test.dart';

TableSchema _accounts({bool audited = true}) => TableSchema(
  'accounts',
  const [
    ColumnSchema(
      name: 'id',
      sqlType: 'uuid',
      catalogType: 'uuid',
      notNull: true,
      primary: true,
    ),
    ColumnSchema(
      name: 'email',
      sqlType: 'text',
      catalogType: 'text',
      notNull: true,
    ),
    ColumnSchema(
      name: 'password_hash',
      sqlType: 'text',
      catalogType: 'text',
      notNull: true,
      secret: true,
    ),
  ],
  audited: audited,
);

const _id = ColumnSchema(
  name: 'id',
  sqlType: 'uuid',
  catalogType: 'uuid',
  notNull: true,
  primary: true,
);

const _ownerId = ColumnSchema(
  name: 'owner_id',
  sqlType: 'uuid',
  catalogType: 'uuid',
  notNull: true,
);

const _teamMembers = MembershipSchema(
  column: 'team_id',
  table: 'team_members',
  group: 'team_id',
  member: 'account_id',
  memberType: 'uuid',
);

TableSchema _expiring({required bool nullable}) => TableSchema(
  'teams',
  [
    _id,
    ColumnSchema(
      name: 'deleted_at',
      sqlType: 'timestamptz',
      catalogType: 'timestamp with time zone',
      notNull: !nullable,
    ),
  ],
  expiry: ('deleted_at', const Duration(days: 30)),
);

void main() {
  test('hands the key and every secret column to the history function', () {
    expect(
      _accounts().auditSql,
      'CREATE TRIGGER "accounts_audit" AFTER INSERT OR UPDATE OR DELETE ON '
      '"accounts" FOR EACH ROW EXECUTE FUNCTION '
      "__audit_row__('id', 'password_hash');",
    );
  });

  test('creates the history trigger only for an audited table', () {
    expect(_accounts().createSql, contains('accounts_audit'));
    expect(_accounts(audited: false).createSql, isNot(contains('audit')));
  });

  test('bounds the index name of a long table and column to 63 bytes', () {
    final table = 'a' * 60;
    final column = 'owner_${'b' * 50}';
    final sql = TableSchema(table, const []).ownerIndexSql(column);
    final name = SqlIdentifier.bounded('${table}_$column');
    expect(name.length, 63);
    expect(sql, startsWith('CREATE INDEX "$name" ON "$table"'));
  });

  test('bounds the key index name of a long materialized view to 63 bytes', () {
    final table = 'v' * 62;
    final sql = TableSchema(
      table,
      const [
        ColumnSchema(
          name: 'id',
          sqlType: 'uuid',
          catalogType: 'uuid',
          notNull: true,
          primary: true,
        ),
      ],
      view: const ViewSchema('SELECT 1', materialized: true),
    ).createSql;
    expect(
      sql,
      contains(
        'CREATE UNIQUE INDEX "${SqlIdentifier.bounded('${table}_key')}"',
      ),
    );
  });

  test('compares the owner in the type of its column in the policy', () {
    final sql = const TableSchema('notes', [
      _id,
      _ownerId,
    ], owner: 'owner_id').rowSecuritySql();
    expect(
      sql,
      contains(
        "\"owner_id\" = nullif(current_setting('fiber.owner', true), '')::uuid",
      ),
    );
    expect(sql, isNot(contains('"owner_id"::text')));
  });

  test('compares the member in the type of its column in the policy', () {
    expect(
      _teamMembers.reachSql(write: false),
      '"team_id" IN (SELECT "team_id" FROM "team_members" WHERE '
      "\"account_id\" = nullif(current_setting('fiber.owner', true), '')::uuid)",
    );
  });

  test('writes the policies of an older database with the owner as text', () {
    final sql = const TableSchema('notes', [
      _id,
      _ownerId,
    ], owner: 'owner_id').textRowSecuritySql('"notes"');
    expect(
      sql,
      contains(
        "\"owner_id\"::text = current_setting('fiber.owner', true)",
      ),
    );
  });

  test('indexes the expiry column only where it is set', () {
    expect(
      _expiring(nullable: true).createSql,
      contains(
        'CREATE INDEX "teams_deleted_at" ON "teams" ("deleted_at") '
        'WHERE "deleted_at" IS NOT NULL;',
      ),
    );
    expect(
      _expiring(nullable: false).createSql,
      contains('CREATE INDEX "teams_deleted_at" ON "teams" ("deleted_at");'),
    );
  });
}
