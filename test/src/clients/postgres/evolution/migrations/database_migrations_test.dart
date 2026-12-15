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

import '../../../../support/clients.dart';
import '../../support/shop_database.dart';

void main() {
  useShopDatabase();

  group('migrations', () {
    test('running them again changes nothing', () async {
      await Postgres.migrate();
      final rows = await Postgres.unscopedSql(
        testSystem,
        r'SELECT count(*) AS n FROM __migrations__ WHERE owner = $1',
        ['test'],
      );
      expect(rows.single.get(const Column<int>('n')), 1);
    });

    test('an applied migration whose SQL changed stops the start-up', () async {
      Migrations.reset();
      Migrations.register('test', const [
        Migration('createorderTable', 'SELECT 1'),
      ]);
      await expectLater(
        Postgres.migrate(),
        throwsA(isA<MigrationError>()),
      );
      Migrations.reset();
      Migrations.register('test', shopMigrations);
    });

    for (final (label, migrations, message) in [
      (
        'a migration inserted before an applied one',
        [const Migration('inserted', 'SELECT 1'), ...shopMigrations],
        'was applied as "createorderTable", and is now "inserted"',
      ),
      (
        'a migration removed from the end',
        const <Migration>[],
        'was applied as "createorderTable", and its list stops before it',
      ),
    ]) {
      test('$label stops the start-up', () async {
        Migrations.reset();
        Migrations.register('test', migrations);
        await expectLater(
          Postgres.migrate(),
          throwsA(
            isA<MigrationError>().having(
              (error) => error.message,
              'message',
              contains(message),
            ),
          ),
        );
        Migrations.reset();
        Migrations.register('test', shopMigrations);
      });
    }
  });
}
