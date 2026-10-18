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
import 'package:scribe/src/clients/postgres/reaction/reactions.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../models/gen/capabilities/database.dart';
import '../support/shop_database.dart' show ok;

const String _first = '01a0f000-0000-7000-8000-000000000001';

const System _system = System.trusted('tests');

final List<Migration> _tables = [
  Migration('create_parcels', parcelTable.schema.createSql),
  const Migration('create_items', '''
CREATE TABLE items (region integer NOT NULL, number integer NOT NULL, label text, PRIMARY KEY (region, number))
  PARTITION BY RANGE (region);
CREATE TABLE items_low PARTITION OF items FOR VALUES FROM (0) TO (100);
'''),
];

void main() {
  late List<RowChange<Object?>> seen;
  late LogRecorder log;

  setUp(() async {
    log = LogRecorder();
    Logger.configure(sink: log.call);
    seen = [];
    await TestDatabase.open();
    Migrations.register('test', _tables);
  });

  tearDown(() async {
    await Reactions.reset();
    await TestDatabase.close();
    Migrations.reset();
    Logger.reset();
  });

  void everything() => parcelTable
    ..onCreated(seen.add)
    ..onUpdated(seen.add)
    ..onDeleted(seen.add);

  Future<List<Row>> sql(String text, [List<Object?> values = const []]) =>
      Postgres.unscopedSql(_system, text, values);

  Future<int> outbox() async => (await sql(
    'SELECT count(*)::int AS n FROM __trigger_outbox__',
  )).single.get(const Column<int>('n'));

  Future<void> deliverAll() async {
    while (await Reactions.deliver() > 0) {}
  }

  Future<void> makeDue() =>
      sql('UPDATE __trigger_outbox__ SET next_attempt_at = now()');

  Future<void> forgetDeclarations() => sql(
    "UPDATE __trigger_declared__ SET seen_at = now() - interval '2 days'",
  );

  Future<void> reinstall(void Function() declare) async {
    await Reactions.reset();
    declare();
    await Reactions.install();
  }

  Future<void> followParcels() => sql(
    "SELECT setval('__follow_parcels__', "
    'extract(epoch FROM clock_timestamp())::bigint + 60)',
  );

  Future<bool> followSequenceExists() async => (await sql(
    "SELECT to_regclass('__follow_parcels__') IS NOT NULL AS found",
  )).single.get(const Column<bool>('found'));

  test(
    'hands a created, an updated and a deleted row to their reactions, read as models',
    () async {
      everything();
      await Postgres.migrate();
      await sql(
        "INSERT INTO parcels (id, status, notes) VALUES ('$_first', 'new', 'n')",
      );
      await sql("UPDATE parcels SET status = 'paid'");
      await sql('DELETE FROM parcels');
      await deliverAll();
      final [created, updated, deleted] = seen;
      expect((created as CreatedRow<Parcel>).row.status, 'new');
      expect(
        created.row.placedAt.isUtc,
        isTrue,
        reason: 'a timestamptz arrives as an ISO string',
      );
      expect(
        ((updated as UpdatedRow<Parcel>).before.status, updated.after.status),
        ('new', 'paid'),
      );
      expect((deleted as DeletedRow<Parcel>).row.status, 'paid');
      expect({created.id, updated.id, deleted.id}, hasLength(3));
      expect(created.id, lessThan(deleted.id));
      expect(
        await outbox(),
        0,
        reason: 'a change leaves once its reaction succeeds',
      );
    },
  );

  test('reads a numeric column of a changed row as the model reads it', () async {
    parcelTable.onCreated(seen.add);
    await Postgres.migrate();
    await sql(
      "INSERT INTO parcels (id, status, price) VALUES ('$_first', 'new', 1234567890.12)",
    );
    await deliverAll();
    expect(
      (seen.single as CreatedRow<Parcel>).row.price,
      Decimal.parse('1234567890.12'),
      reason:
          'to_jsonb writes a numeric as a number, which the model reads as text',
    );
  });

  test('records nothing for an operation without a reaction', () async {
    parcelTable.onUpdated(seen.add);
    await Postgres.migrate();
    await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
    await sql('DELETE FROM parcels');
    expect(await outbox(), 0);
  });

  test(
    'skips an update that changes nothing, and compares a json column',
    () async {
      parcelTable.onUpdated(seen.add);
      await Postgres.migrate();
      await sql(
        '''INSERT INTO parcels (id, status, extra) VALUES ('$_first', 'new', '{"a": 1}')''',
      );
      await sql("UPDATE parcels SET status = 'new'");
      await sql('''UPDATE parcels SET extra = '{"a": 1}'::json''');
      expect(await outbox(), 0);
      await sql('''UPDATE parcels SET extra = '{"a": 2}'::json''');
      expect(await outbox(), 1);
    },
  );

  test(
    'tells which fields an update changed, comparing values by content',
    () async {
      parcelTable.onUpdated(seen.add);
      await Postgres.migrate();
      await sql(
        'INSERT INTO parcels (id, status, notes, extra) '
        "VALUES ('$_first', 'new', 'n', '{\"a\": [1]}')",
      );
      await sql(
        "UPDATE parcels SET status = 'paid', extra = '{\"a\": [1]}'::json",
      );
      await deliverAll();
      final change = seen.single as UpdatedRow<Parcel>;
      expect(
        (
          change.changed((o) => o.status),
          change.changed((o) => o.notes),
          change.changed((o) => o.extra),
        ),
        (true, false, false),
        reason: 'an equal JSON value read twice is two objects, not a change',
      );
    },
  );

  test('sees nothing of a transaction that rolled back', () async {
    everything();
    await Postgres.migrate();
    await expectLater(
      Postgres.transaction(() async {
        await sql(
          "INSERT INTO parcels (id, status) VALUES ('$_first', 'ghost')",
        );
        throw StateError('abort');
      }),
      throwsStateError,
    );
    expect(await Reactions.deliver(), 0);
  });

  test('never runs one change twice from deliveries running together', () async {
    everything();
    await Postgres.migrate();
    await sql(
      r'INSERT INTO parcels (id, status) SELECT gen_random_uuid(), $1 || g FROM generate_series(1, 500) g',
      ['n'],
    );
    while ((await Future.wait([
      for (var delivery = 0; delivery < 4; delivery++) Reactions.deliver(),
    ])).any((claimed) => claimed > 0)) {}
    expect(seen.map((change) => change.id).toSet(), hasLength(500));
    expect(seen, hasLength(500));
  });

  test('hands over a row of several hundred kilobytes', () async {
    everything();
    await Postgres.migrate();
    await sql(
      "INSERT INTO parcels (id, status, notes) VALUES ('$_first', 'new', \$1)",
      ['x' * (300 * 1024)],
    );
    await deliverAll();
    expect(
      (seen.single as CreatedRow<Parcel>).row.notes,
      hasLength(300 * 1024),
    );
  });

  test('names a partitioned table by its parent', () async {
    itemTable.onCreated(seen.add);
    await Postgres.migrate();
    await sql("INSERT INTO items VALUES (3, 7, 'seven')");
    await deliverAll();
    expect((seen.single as CreatedRow<Item>).row.label, 'seven');
  });

  test(
    'keeps a change until its reaction succeeds, waiting before each new attempt',
    () async {
      var runs = 0;
      parcelTable.onCreated((change) {
        runs++;
        if (runs == 1) throw StateError('first run fails');
      });
      await Postgres.migrate();
      await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
      expect(await Reactions.deliver(), 1);
      expect((runs, await outbox()), (1, 1));
      expect(
        await Reactions.deliver(),
        0,
        reason: 'a failed change waits for its next attempt',
      );
      await makeDue();
      await deliverAll();
      expect((runs, await outbox()), (2, 0));
      expect(
        log.entries.map((e) => e['message']),
        contains('reaction failed, tried again later'),
      );
    },
  );

  test(
    'marks a change failed after its last attempt, and runs it again once retried',
    () async {
      var broken = true;
      parcelTable.onCreated((change) {
        if (broken) throw StateError('broken reaction');
        seen.add(change);
      });
      await Postgres.migrate();
      await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
      for (var attempt = 0; attempt < Reactions.maxAttempts; attempt++) {
        await makeDue();
        expect(await Reactions.deliver(), 1, reason: 'attempt ${attempt + 1}');
      }
      await makeDue();
      expect(await Reactions.deliver(), 0, reason: 'a failed change waits');
      final backlog = await Postgres.changeBacklog();
      expect((backlog.waiting, backlog.failed), (0, 1));
      final error = await sql('SELECT last_error FROM __trigger_outbox__');
      expect(
        error.single.get(const Column<String>('last_error')),
        contains('broken reaction'),
      );
      expect(
        log.entries.map((e) => e['message']),
        contains('reaction failed for good, change kept'),
      );
      broken = false;
      expect(await Postgres.retryFailedChanges(_system), 1);
      await deliverAll();
      expect(seen, hasLength(1));
      expect(await outbox(), 0);
    },
  );

  test(
    'leaves a change another instance claimed, and takes it once the claim lapses',
    () async {
      everything();
      await Postgres.migrate();
      await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
      await sql(
        "UPDATE __trigger_outbox__ SET claimed_until = now() + interval '1 minute'",
      );
      expect(await Reactions.deliver(), 0);
      await sql(
        "UPDATE __trigger_outbox__ SET claimed_until = now() - interval '1 second'",
      );
      expect(await Reactions.deliver(), 1);
      expect(seen, hasLength(1));
    },
  );

  test('waits longer after each failed attempt, up to its cap', () {
    expect(
      [
        for (final attempt in [1, 2, 3, 7, 20]) Reactions.retryDelay(attempt),
      ],
      [
        const Duration(seconds: 10),
        const Duration(seconds: 20),
        const Duration(seconds: 40),
        Reactions.maxRetry,
        Reactions.maxRetry,
      ],
    );
  });

  test(
    'journals no bypass for the statements of the reactions themselves',
    () async {
      parcelTable.onCreated((_) => throw StateError('down'));
      log.clear();
      await Postgres.migrate();
      await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
      log.clear();
      for (var turn = 0; turn < 3; turn++) {
        await Reactions.deliver();
      }
      await Postgres.changeBacklog();
      expect(
        [
          for (final entry in log.entries)
            if (entry['message'] == 'owner filter bypassed') entry['origin'],
        ],
        isEmpty,
        reason: 'a delivery, a failed reaction and the backlog serve no caller',
      );
      await sql('UPDATE __trigger_outbox__ SET failed_at = now()');
      log.clear();
      expect(await Postgres.retryFailedChanges(_system), 1);
      final bypasses = [
        for (final entry in log.entries)
          if (entry['message'] == 'owner filter bypassed') entry['verb'],
      ];
      expect(bypasses, [
        'UPDATE',
      ], reason: 'retryFailedChanges journals its proof once');
      log.clear();
      await Reactions.reset();
      parcelTable.onCreated(seen.add);
      await Reactions.install();
      await Reactions.deliver();
      expect(
        [
          for (final entry in log.entries)
            if (entry['message'] == 'owner filter bypassed') entry,
        ],
        isEmpty,
        reason: 'neither the install nor a delivery serves a caller',
      );
    },
  );

  test(
    'keeps the changes and the capture of a reaction another release declares',
    () async {
      everything();
      await Postgres.migrate();
      await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
      await reinstall(() => parcelTable.onDeleted(seen.add));
      await sql("UPDATE parcels SET status = 'paid'");
      expect(
        await outbox(),
        2,
        reason: 'an instance of an older release starts during a deployment',
      );
      await reinstall(() {});
      await sql("UPDATE parcels SET status = 'sent'");
      expect(await outbox(), 3, reason: 'an instance that declares nothing');
    },
  );

  test(
    'drops the function, the Postgres triggers and the changes of a table no longer watched',
    () async {
      everything();
      await Postgres.migrate();
      await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
      await forgetDeclarations();
      await reinstall(() {});
      await sql("UPDATE parcels SET status = 'paid'");
      expect(await outbox(), 0);
      final left = await sql(
        "SELECT (SELECT count(*) FROM pg_trigger WHERE tgrelid = 'parcels'::regclass "
        'AND NOT tgisinternal)::int + (SELECT count(*) FROM pg_proc WHERE proname LIKE '
        r"'\_\_trigger\_%' AND pronamespace = current_schema()::regnamespace)::int AS n",
      );
      expect(left.single.get(const Column<int>('n')), 0);
    },
  );

  test('deletes the changes of an operation no longer reacted to', () async {
    everything();
    await Postgres.migrate();
    await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
    await sql('DELETE FROM parcels');
    await forgetDeclarations();
    await reinstall(() => parcelTable.onDeleted(seen.add));
    final left = await sql('SELECT operation FROM __trigger_outbox__');
    expect(left.map((row) => row.get(const Column<String>('operation'))), [
      'DELETE',
    ]);
  });

  test(
    'leaves in the outbox the changes of a table it does not react to',
    () async {
      everything();
      await Postgres.migrate();
      await sql(
        'INSERT INTO __trigger_outbox__ (table_name, operation, new_row) '
        '''VALUES ('items', 'INSERT', '{"label": "x"}')''',
      );
      expect(await Reactions.deliver(), 0);
      expect((await Postgres.changeBacklog()).waiting, 1);
    },
  );

  test('writes nothing when the database already matches', () async {
    everything();
    itemTable.onUpdated(seen.add);
    await Postgres.migrate();
    const catalog =
        "SELECT (SELECT string_agg(t.oid::text, ',' ORDER BY t.oid) FROM pg_trigger t "
        'JOIN pg_class c ON c.oid = t.tgrelid WHERE c.relnamespace = current_schema()::regnamespace '
        "AND NOT t.tgisinternal) || '/' || (SELECT string_agg(p.xmin::text, ',' ORDER BY p.oid) "
        'FROM pg_proc p WHERE p.pronamespace = current_schema()::regnamespace) AS state';
    final before = (await sql(
      catalog,
    )).single.get(const Column<String>('state'));
    await Reactions.install();
    final after = (await sql(
      catalog,
    )).single.get(const Column<String>('state'));
    expect(after, before);
  });

  test('puts back a Postgres trigger someone disabled', () async {
    everything();
    await Postgres.migrate();
    await sql('ALTER TABLE parcels DISABLE TRIGGER __trigger_row__');
    await Reactions.install();
    await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
    expect(await outbox(), 1);
  });

  test('installs once when several instances start together', () async {
    everything();
    await Postgres.migrate();
    await Reactions.reset();
    await forgetDeclarations();
    itemTable.onCreated(seen.add);
    await Future.wait([for (var i = 0; i < 4; i++) Reactions.install()]);
    final watched = await sql(
      'SELECT c.relname::text AS name FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid '
      'WHERE c.relnamespace = current_schema()::regnamespace AND NOT t.tgisinternal '
      'AND t.tgparentid = 0',
    );
    expect(watched.map((row) => row.get(const Column<String>('name'))), [
      'items',
    ]);
  });

  test('refuses to install on a missing table', () async {
    ghostTable.onCreated(seen.add);
    await expectLater(
      Postgres.migrate(),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('nowhere'),
        ),
      ),
    );
  });

  test(
    'reports how many changes wait, since when, and how many failed',
    () async {
      everything();
      await Postgres.migrate();
      final empty = await Postgres.changeBacklog();
      expect((empty.waiting, empty.oldest, empty.failed), (0, null, 0));
      await sql(
        'INSERT INTO parcels (id, status) SELECT gen_random_uuid(), g::text FROM generate_series(1, 3) g',
      );
      final backlog = await Postgres.changeBacklog();
      expect((backlog.waiting, backlog.failed), (3, 0));
      expect(backlog.oldest, isNotNull);
    },
  );

  test('delivers several full batches without waiting between them', () async {
    everything();
    await Postgres.migrate();
    await sql(
      'INSERT INTO parcels (id, status) SELECT gen_random_uuid(), g::text FROM generate_series(1, 150) g',
    );
    final clock = Stopwatch()..start();
    Postgres.start();
    while ((await Postgres.changeBacklog()).waiting > 0 &&
        clock.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(seen, hasLength(150));
    expect(
      clock.elapsed,
      lessThan(Reactions.interval * 2),
      reason: 'three batches would take two intervals if the delivery waited',
    );
  });

  test(
    'refuses a reaction on a view, a table of the server, or a table too long',
    () {
      for (final declare in [
        () => orderTotalTable.onCreated(seen.add),
        () => vaultTable.onCreated(seen.add),
        () => longTable.onCreated(seen.add),
      ]) {
        expect(declare, throwsArgumentError);
      }
    },
  );

  test('refuses a second reaction to one operation', () {
    parcelTable.onCreated(seen.add);
    expect(
      () => parcelTable.onCreated(seen.add),
      throwsA(isA<DuplicateDeclarationError>()),
    );
  });

  test('refuses a reaction added once the reactions are installed', () async {
    parcelTable.onCreated(seen.add);
    await Postgres.migrate();
    expect(() => parcelTable.onDeleted(seen.add), throwsStateError);
  });

  TableClient<Parcel, ParcelId, ParcelWhere, ParcelUpdate, ParcelDraft>
  watchedParcels(FutureOr<void> Function(RowChange<Parcel> change) watcher) =>
      TableClient(
        parcelTable.schema,
        read: parcelTable.read,
        write: parcelTable.write,
        columns: parcelTable.columns,
        updates: parcelTable.updates,
        watcher: watcher,
      );

  test(
    'tells a watcher of every operation, beside the reaction to one of them',
    () async {
      final watched = <RowChange<Parcel>>[];
      watchedParcels(watched.add);
      parcelTable.onCreated(seen.add);
      await Postgres.migrate();
      await followParcels();
      await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
      await sql("UPDATE parcels SET status = 'paid'");
      await sql('DELETE FROM parcels');
      await deliverAll();
      expect(seen, hasLength(1), reason: 'the reaction is to inserts alone');
      expect(watched.map((change) => change.runtimeType.toString()), [
        'CreatedRow<Parcel>',
        'UpdatedRow<Parcel>',
        'DeletedRow<Parcel>',
      ]);
      expect(watched.first.id, seen.single.id);
      expect(await outbox(), 0);
    },
  );

  test(
    'fails a change a reaction waits for when its watcher throws',
    () async {
      watchedParcels((_) => throw StateError('watcher down'));
      parcelTable.onCreated(seen.add);
      await Postgres.migrate();
      await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
      await deliverAll();
      final [row] = await sql(
        'SELECT attempts, last_error FROM __trigger_outbox__',
      );
      expect(row.get(const Column<int>('attempts')), 1);
      expect(row.get(const Column<String>('last_error')), contains('watcher'));
    },
  );

  test(
    'deletes a change only a watcher is told of as it claims it, even when the watcher throws',
    () async {
      final watched = <RowChange<Parcel>>[];
      watchedParcels((change) {
        watched.add(change);
        if (change is UpdatedRow<Parcel>) throw StateError('watcher down');
      });
      parcelTable.onCreated(seen.add);
      await Postgres.migrate();
      await followParcels();
      await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
      await sql("UPDATE parcels SET status = 'paid'");
      await sql('DELETE FROM parcels');
      await deliverAll();
      expect(watched, hasLength(3));
      expect(await outbox(), 0, reason: 'a watched change is told once');
      expect(
        log.entries
            .where(
              (entry) => entry['message'] == 'watcher failed, change dropped',
            )
            .map((entry) => entry['operation']),
        ['UPDATE'],
      );
      await deliverAll();
      expect(watched, hasLength(3), reason: 'nothing is told twice');
    },
  );

  ParcelDraft parcel(int number) => ParcelDraft(
    id: ParcelId('01a0f000-0000-7000-8000-${'$number'.padLeft(12, '0')}'),
    status: 'new',
  );

  Future<void> reactedTo(int count) async {
    final clock = Stopwatch()..start();
    while (seen.length < count && clock.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  }

  test(
    'delivers each change the server writes once it commits, not at the next turn',
    () async {
      parcelTable.onCreated(seen.add);
      await Postgres.migrate();
      Postgres.start();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final clock = Stopwatch()..start();
      for (var number = 1; number <= 10; number++) {
        ok(await parcelTable.insert(parcel(number)));
        await reactedTo(number);
      }
      expect(seen, hasLength(10));
      expect(
        clock.elapsed,
        lessThan(Reactions.interval * 2),
        reason:
            'ten changes left to the next turn wait five intervals on '
            'average',
      );
    },
  );

  test(
    'leaves a change of a transaction for the turn after its commit',
    () async {
      parcelTable.onCreated(seen.add);
      await Postgres.migrate();
      Postgres.start();
      await Postgres.transaction(() async {
        ok(await parcelTable.insert(parcel(1)));
        await Future<void>.delayed(Reactions.interval * 1.5);
        expect(seen, isEmpty, reason: 'the change is invisible before');
      });
      await reactedTo(1);
      expect(seen, hasLength(1));
    },
  );

  test(
    'captures an operation only a watcher watches while the table is followed',
    () async {
      final watched = <RowChange<Parcel>>[];
      watchedParcels(watched.add);
      parcelTable.onCreated(seen.add);
      await Postgres.migrate();
      await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
      await sql("UPDATE parcels SET status = 'paid'");
      expect(await outbox(), 1, reason: 'the update is not followed yet');
      await followParcels();
      await sql("UPDATE parcels SET status = 'sent'");
      await sql('DELETE FROM parcels');
      await deliverAll();
      expect(watched.map((change) => change.runtimeType.toString()), [
        'CreatedRow<Parcel>',
        'UpdatedRow<Parcel>',
        'DeletedRow<Parcel>',
      ]);
      expect((watched[1] as UpdatedRow<Parcel>).after.status, 'sent');
      expect(seen, hasLength(1));
    },
  );

  test('drops the follow sequence once no watcher needs it', () async {
    watchedParcels((_) {});
    await Postgres.migrate();
    expect(await followSequenceExists(), isTrue);
    await reinstall(everything);
    expect(await followSequenceExists(), isFalse);
    await sql("UPDATE parcels SET status = 'paid'");
    await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
    expect(await outbox(), 1, reason: 'every operation has a reaction');
  });

  test(
    'captures whole an operation another release still reacts to',
    () async {
      watchedParcels((_) {});
      await Postgres.migrate();
      await sql(
        'UPDATE __trigger_declared__ SET reacted_at = now() '
        "WHERE table_name = 'parcels' AND operation = 'UPDATE'",
      );
      await reinstall(() => watchedParcels((_) {}));
      await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
      await sql("UPDATE parcels SET status = 'paid'");
      expect(
        await outbox(),
        1,
        reason: 'the update waits for the reaction of the other release',
      );
    },
  );

  test('refuses a watcher once the reactions are installed', () async {
    parcelTable.onCreated(seen.add);
    await Postgres.migrate();
    expect(() => watchedParcels((_) {}), throwsStateError);
  });
}
