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
import '../support/shop_database.dart';

void main() {
  useShopDatabase();

  group('rules', () {
    BookingDraft booking({
      Duration length = const Duration(hours: 1),
      String code = 'AB12',
      String? cardId = 'card_1',
      String? transferId,
    }) {
      final start = DateTime.utc(2026, 10, 3, 9);
      return BookingDraft(
        id: BookingId(Identifier.next()),
        startsAt: start,
        endsAt: start.add(length),
        code: code,
        cardId: cardId,
        transferId: transferId,
      );
    }

    test('refuses two bookings of one room that overlap', () async {
      final room = ArticleId(Identifier.next());
      BookingDraft at(int from, int to, {ArticleId? in_}) => BookingDraft(
        id: BookingId(Identifier.next()),
        startsAt: DateTime.utc(2026, 10, 3, from),
        endsAt: DateTime.utc(2026, 10, 3, to),
        code: 'R$from$to',
        cardId: 'card_1',
        roomId: in_ ?? room,
        slot: PgRange(
          DateTime.utc(2026, 10, 3, from),
          DateTime.utc(2026, 10, 3, to),
        ),
      );
      ok(await bookingTable.insert(at(9, 11)));
      expect(
        refusalKind(await bookingTable.insert(at(10, 12))),
        RefusalKind.conflict,
        reason: 'the room is taken from 10 to 11',
      );
      ok(await bookingTable.insert(at(11, 12)));
      ok(
        await bookingTable.insert(
          at(10, 12, in_: ArticleId(Identifier.next())),
        ),
      );
      await Postgres.verify([bookingTable.schema]);
      await Postgres.unscopedSql(
        testSystem,
        'ALTER TABLE bookings DROP CONSTRAINT bookings_room_id_slot_excl',
      );
      await expectLater(
        Postgres.verify([bookingTable.schema]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            contains(
              'bookings lacks the rule EXCLUDE USING gist (room_id WITH =, '
              'slot WITH &&)',
            ),
          ),
        ),
      );
      await Postgres.unscopedSql(
        testSystem,
        'ALTER TABLE bookings ADD ${bookingTable.schema.exclusionSql.single}',
      );
    });

    test('keeps the rules between and on columns in the database', () async {
      final stored = ok(await bookingTable.insert(booking()));
      expect(stored.codeKey, 'ab12', reason: 'Postgres computes the key');
      for (final (label, draft) in [
        ('ends before it starts', booking(length: const Duration(hours: -1))),
        ('pays twice', booking(transferId: 'wire-1')),
        ('pays nothing', booking(cardId: null)),
        ('has a code too short', booking(code: 'A')),
        ('has a card of another shape', booking(cardId: 'visa')),
      ]) {
        expect(
          await bookingTable.insert(draft),
          isA<Rejected<Booking>>(),
          reason: 'a booking that $label',
        );
      }
      expect(
        refusalKind(await bookingTable.insert(booking(cardId: 'card_2'))),
        RefusalKind.conflict,
        reason: 'one booking per code and start',
      );
      await Postgres.verify([bookingTable.schema]);
      await Postgres.unscopedSql(
        testSystem,
        'ALTER TABLE bookings DROP CONSTRAINT bookings_check',
      );
      await expectLater(
        Postgres.verify([bookingTable.schema]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            contains('bookings lacks the rule ((starts_at < ends_at))'),
          ),
        ),
      );
      await Postgres.unscopedSql(
        testSystem,
        'ALTER TABLE bookings ADD CHECK (starts_at < ends_at)',
      );
    });
  });

  group('limits', () {
    test(
      'counts the queries of a request, and writes a slow one down',
      () async {
        final journal = LogRecorder();
        Logger.configure(sink: journal.call, format: LogFormat.json);
        addTearDown(() => Logger.configure(sink: LogRecorder().call));
        final scope = RequestScope(requestId: 'req-counted')..identify(account(alice));
        await RequestScope.run(scope, () async {
          await orderTable.all.count();
          await Postgres.unscopedSql(testSystem, 'SELECT pg_sleep(0.6)');
        });
        expect(scope.tallies['db_queries'], 2);
        expect(scope.tallies['db_ms'], greaterThan(600));
        final slow = [
          for (final entry in journal.entries)
            if (entry['message'] == 'slow query') entry,
        ];
        expect(slow, hasLength(1), reason: 'only the sleep is slow');
        expect(slow.single['verb'], 'SELECT');
      },
    );

    test('sets the time limits of each connection in Postgres', () async {
      final rows = await Postgres.unscopedSql(
        testSystem,
        "SELECT current_setting('statement_timeout') AS statement, "
        "current_setting('lock_timeout') AS lock, "
        "current_setting('idle_in_transaction_session_timeout') AS idle",
      );
      final row = rows.single;
      expect(
        (
          row.get(const Column<String>('statement')),
          row.get(const Column<String>('lock')),
          row.get(const Column<String>('idle')),
        ),
        ('30s', '10s', '1min'),
      );
    });
  });
}
