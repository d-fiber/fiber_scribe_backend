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
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../models/gen/capabilities/database.dart';

const System _system = System.trusted('tests');

Future<String> _application(Future<List<Row>> Function() read) async =>
    (await read()).single.get(const Column<String>('name'));

void main() {
  setUp(() async {
    Logger.configure(sink: LogRecorder().call);
    await TestDatabase.open(withReplica: true);
    Migrations.register('test', [
      Migration('create_teams', teamTable.schema.createSql),
    ]);
    await Postgres.migrate();
  });

  tearDown(() async {
    await TestDatabase.close();
    Migrations.reset();
    Logger.reset();
  });

  test(
    'reads from the replica only what asks for it, outside a transaction',
    () async {
      expect(
        await Postgres.readSession(
          fromReplica: true,
        ).execute("SELECT current_setting('application_name')").then((rows) => rows.single[0]),
        'backend-replica',
      );
      expect(
        await Postgres.readSession(
          fromReplica: false,
        ).execute("SELECT current_setting('application_name')").then((rows) => rows.single[0]),
        'backend',
      );
      expect(
        await Postgres.transaction(
          () => Postgres.readSession(
            fromReplica: true,
          ).execute("SELECT current_setting('application_name')").then((rows) => rows.single[0]),
        ),
        'backend',
        reason: 'a transaction reads its own writes, on the database',
      );
      await teamTable.insert(TeamDraft(id: TeamId(Identifier.next())));
      expect(await teamTable.all.fromReplica().count(), 1);
      expect(
        await _application(
          () => Postgres.unscopedSql(
            _system,
            "SELECT current_setting('application_name') AS name",
          ),
        ),
        'backend',
      );
    },
  );
}
