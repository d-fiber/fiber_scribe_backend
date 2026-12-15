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

void main() {
  test('gathers the SQL of the differences, and keeps the others as notes', () {
    const missing = '- orders.note does not exist:\nALTER TABLE "orders" ADD COLUMN "note" text;';
    const required =
        '- orders.legacy refuses null without a default, and the model does '
        'not write it, so every insert fails.';
    const index =
        '- orders lacks the index btree (owner_id):\nCREATE INDEX '
        '"orders_owner_id" ON "orders" ("owner_id");';
    final draft = MigrationDraft.of(const [missing, required, index]);
    expect(draft.sql, [
      'ALTER TABLE "orders" ADD COLUMN "note" text;',
      'CREATE INDEX "orders_owner_id" ON "orders" ("owner_id");',
    ]);
    expect(draft.notes.single, startsWith('orders.legacy refuses null'));
    expect(
      draft.file,
      'ALTER TABLE "orders" ADD COLUMN "note" text;\n'
      'CREATE INDEX "orders_owner_id" ON "orders" ("owner_id");\n',
    );
  });

  test('writes the SQL as it is, three quotes, backslashes and dollars '
      'included', () {
    const body =
        r"CREATE FUNCTION f() RETURNS text AS $$ SELECT '''a\b''' $$ "
        'LANGUAGE sql;';

    expect(MigrationDraft.of(const ['- f:\n$body']).file, '$body\n');
  });

  test('is empty when the database matches the models', () {
    expect(MigrationDraft.of(const []).isEmpty, isTrue);
  });
}
