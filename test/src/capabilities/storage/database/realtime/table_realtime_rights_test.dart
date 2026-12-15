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

import 'dart:convert';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/shared/realtime/realtime_bus.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../../clients/postgres/models/gen/capabilities/database.dart';
import '../../../../clients/postgres/support/shop_database.dart';

void main() {
  useShopDatabase();

  late int reads;
  late LogRecorder log;

  setUp(() {
    reads = 0;
    log = LogRecorder();
    Logger.configure(sink: log.call);
    RealtimeCapability.useMemory();
  });

  TableRealtime<Order, OrderWhere> byOwner() => TableRealtime(
    'orders',
    table: 'orders',
    key: 'owner_id',
    primaryKey: const ['id'],
    read: (filter) {
      reads++;
      return orderTable.where(filter).one();
    },
    columns: OrderWhere.new,
    perCaller: true,
  );

  RealtimeEvent change(int number, String kind, Order order) => RealtimeEvent(
    'orders:${order.ownerId}',
    jsonEncode({
      'change': number,
      'kind': kind,
      'primaryKey': {'id': order.id},
    }),
  );

  Map<String, Object?>? decoded(RealtimeEvent? event) =>
      event == null ? null : jsonDecode(event.data) as Map<String, Object?>;

  Future<Order> aliceOrder() async => ok(await asCaller(account(alice), () => orderTable.insert(orderDraft())));

  test(
    'shows the row to the caller who reads it, and left to one who does not',
    () async {
      final order = await aliceOrder();
      final realtime = byOwner();
      final topic = realtime.topic(alice);
      final updated = change(5, 'updated', order);

      final seen = decoded(await realtime.view(updated, account(alice), topic));
      final hidden = decoded(await realtime.view(updated, account(bob), topic));

      expect(seen?['row'], containsPair('status', 'new'));
      expect(hidden, {
        'change': 5,
        'kind': 'left',
        'primaryKey': {'id': '${order.id}'},
      });
      expect(
        await realtime.view(
          change(6, 'created', order),
          account(bob),
          topic,
        ),
        isNull,
        reason: 'a creation nobody may read is not told',
      );
      expect(
        decoded(
          await realtime.view(change(7, 'deleted', order), account(bob), topic),
        ),
        {
          'change': 7,
          'kind': 'deleted',
          'primaryKey': {'id': '${order.id}'},
        },
        reason: 'a deletion carries the key alone',
      );
    },
  );

  test(
    'shows a row moved to another owner as left to the one before',
    () async {
      final order = await aliceOrder();
      await DatabaseCapability.unscopedSql(
        testSystem,
        r'UPDATE orders SET owner_id = $1 WHERE id = $2',
        [bob, order.id],
      );
      final realtime = byOwner();
      final updated = change(8, 'updated', order);

      final before = decoded(
        await realtime.view(updated, account(alice), realtime.topic(alice)),
      );
      final after = decoded(
        await realtime.view(updated, account(bob), realtime.topic(bob)),
      );

      expect(before?['kind'], 'left');
      expect(before, isNot(contains('row')));
      expect(after?['row'], containsPair('owner_id', '$bob'));
    },
  );

  test(
    'reads the row once per caller and event, whatever its sockets',
    () async {
      final order = await aliceOrder();
      final realtime = byOwner();
      final topic = realtime.topic(alice);
      final updated = change(5, 'updated', order);

      final shown = await Future.wait([
        realtime.view(updated, account(alice), topic),
        realtime.view(updated, account(alice), topic),
        realtime.view(updated, account(bob), topic),
      ]);

      expect(reads, 2, reason: 'one read for alice, one for bob');
      expect(identical(shown[0], shown[1]), isTrue);
    },
  );

  test('drops and logs an event that is not a change of the table', () async {
    final realtime = byOwner();
    final forged = RealtimeEvent('orders:$alice', '{"kind":"updated"}');

    expect(
      await realtime.view(forged, account(alice), realtime.topic(alice)),
      isNull,
    );
    expect(reads, 0);
    expect(
      log.entries.map((entry) => entry['message']),
      contains('event dropped, it is not a change of the table'),
    );
  });

  test('sends no row through the bus for a table read per caller', () async {
    final order = await aliceOrder();
    final realtime = byOwner();
    final published = RealtimeBus.current.listen([realtime.topic(alice)]).first;

    await realtime.announce(CreatedRow(id: 9, at: DateTime.now(), row: order));

    expect(jsonDecode((await published).data), {
      'change': 9,
      'kind': 'created',
      'primaryKey': {'id': '${order.id}'},
    });
  });
}
