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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../models/gen/capabilities/database.dart';
import '../support/shop_database.dart';

void main() {
  useShopDatabase();

  group('views', () {
    Future<void> orders() async {
      await asCaller(account(alice), () async {
        ok(await orderTable.insert(orderDraft()));
        ok(await orderTable.insert(orderDraft()));
      });
      await asCaller(account(bob), () async {
        ok(await orderTable.insert(orderDraft()));
      });
    }

    test(
      'reads a view under the rights of its caller, and never writes',
      () async {
        await orders();
        final mine = await asCaller(
          account(alice),
          () => orderTotalTable.all.get(),
        );
        expect(
          [for (final row in mine) (row.ownerId, row.orders)],
          [(alice, 2)],
          reason: 'the view reads orders under the row-level security of alice',
        );
        expect(await orderTotalTable.unscoped(testSystem).all.count(), 2);
        expect(
          () => orderTotalTable.all.entireTable().delete(),
          throwsStateError,
        );
        await Postgres.verify([orderTotalTable.schema]);
        await Postgres.unscopedSql(
          testSystem,
          'ALTER VIEW order_totals RESET (security_invoker)',
        );
        await expectLater(
          Postgres.verify([orderTotalTable.schema]),
          throwsA(
            isA<SchemaMismatchError>().having(
              (error) => error.message,
              'message',
              contains(
                'the view order_totals reads with the rights of its owner',
              ),
            ),
          ),
        );
        await Postgres.unscopedSql(
          testSystem,
          'ALTER VIEW order_totals SET (security_invoker = true)',
        );
      },
    );

    test('reads a materialized view past the owner filter only', () async {
      await orders();
      await orderCountTable.refresh(testSystem);
      expect(await orderCountTable.unscoped(testSystem).all.count(), 2);
      expect(
        await asCaller(account(alice), () => orderCountTable.all.count()),
        0,
        reason: 'a materialized view holds every owner, and no security',
      );
      final counted = await orderCountTable.unscoped(testSystem).find(alice);
      expect(counted?.orders, 2);
      await Postgres.verify([orderCountTable.schema]);
    });
  });
}
