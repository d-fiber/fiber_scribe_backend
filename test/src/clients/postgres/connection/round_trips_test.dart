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

import 'dart:io';

import 'package:engine/services.dart';
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/clients/postgres/database/database.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../models/gen/capabilities/database.dart';
import '../support/postgres_relay.dart';
import '../support/shop_database.dart';

void main() {
  useShopDatabase();

  late PostgresRelay relay;

  final url = Uri.parse(Platform.environment['DATABASE_TEST_URL']!);

  setUpAll(() async {
    relay = await PostgresRelay.start(url.host, url.port);
    await Postgres.close();
    await Postgres.open(
      '${url.replace(host: '127.0.0.1', port: relay.port)}'
      '&schema=${TestDatabase.schema}',
    );
  });

  tearDownAll(() async {
    await Postgres.close();
    await Postgres.open('$url&schema=${TestDatabase.schema}');
    await relay.close();
  });

  Future<int> exchangesOf(Future<void> Function() body) async {
    await Postgres.internalSql('SELECT 1');
    final before = relay.exchanges;
    await body();
    return relay.exchanges - before;
  }

  test(
    'a write, a raw read and an engine write in one transaction take '
    'eight exchanges',
    () async {
      final exchanges = await exchangesOf(
        () => asCaller(
          account(alice),
          () => Postgres.transaction(() async {
            ok(await orderTable.insert(orderDraft()));
            await Postgres.unscopedSql(
              testSystem,
              'SELECT count(*) FROM notes',
            );
            await Postgres.internalSql(
              r'INSERT INTO notes (id, body) VALUES (gen_random_uuid(), $1)',
              ['mail'],
            );
          }),
        ),
      );
      expect(
        exchanges,
        8,
        reason:
            'BEGIN with the scope of alice and the savepoint of the write, '
            'the insert, the release with the scope of the system, the '
            'description of the raw read, the read, the close of its '
            'description, the engine write, then COMMIT',
      );
    },
  );

  test('a read of a guarded table outside a transaction takes three', () async {
    final exchanges = await exchangesOf(
      () => asCaller(account(alice), () => orderTable.all.get()),
    );
    expect(
      exchanges,
      3,
      reason: 'BEGIN with the scope, the read, COMMIT',
    );
  });

  test(
    'a guarded read waits for one round trip outside a transaction, two '
    'inside one',
    () async {
      const delay = Duration(milliseconds: 150);
      final slow = await PostgresRelay.start(url.host, url.port, delay: delay);
      await Postgres.close();
      await Postgres.open(
        '${url.replace(host: '127.0.0.1', port: slow.port)}'
        '&schema=${TestDatabase.schema}',
      );
      addTearDown(() async {
        await Postgres.close();
        await Postgres.open(
          '${url.replace(host: '127.0.0.1', port: relay.port)}'
          '&schema=${TestDatabase.schema}',
        );
        await slow.close();
      });
      Future<Duration> timed(Future<void> Function() body) async {
        final watch = Stopwatch()..start();
        await asCaller(account(alice), body);
        return watch.elapsed;
      }

      await timed(() => orderTable.all.get());
      final alone = await timed(() => orderTable.all.get());
      final inside = await timed(
        () => Postgres.transaction(() => orderTable.all.get()),
      );
      expect(
        alone,
        lessThan(delay * 2),
        reason: 'BEGIN with the scope, the read and COMMIT leave together',
      );
      expect(
        inside,
        lessThan(delay * 3),
        reason: 'BEGIN with the scope leaves with the read, then COMMIT',
      );
    },
  );

  test('a transaction that throws gives its connection back', () async {
    await Postgres.internalSql('SELECT 1');
    final opened = relay.accepted;
    await expectLater(
      asCaller(
        account(alice),
        () => Postgres.transaction(() async {
          await orderTable.all.count();
          throw const Refusal.conflict('taken');
        }),
      ),
      throwsA(isA<Refusal>()),
    );
    await expectLater(
      Postgres.transaction(
        () => Postgres.unscopedSql(
          testSystem,
          r'INSERT INTO customers (id) VALUES ($1::uuid)',
          [alice],
        ),
      ),
      throwsA(isA<PostgresServerError>()),
    );
    await Postgres.internalSql('SELECT 1');
    expect(relay.accepted, opened, reason: 'no connection was opened again');
  });

  test('an engine statement outside a transaction takes one', () async {
    final exchanges = await exchangesOf(
      () => Postgres.internalSql('SELECT count(*) FROM notes'),
    );
    expect(exchanges, 1);
  });
}
