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
import 'dart:convert';

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_bus.dart';
import 'package:scribe/src/capabilities/shared/realtime/transport/realtime_transport.dart';
import 'package:scribe/src/clients/postgres/reaction/reactions.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_client.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/testing.dart';
import 'package:test/test.dart';

import '../../../../clients/postgres/models/gen/capabilities/database.dart';

const String _first = '01a0f000-0000-7000-8000-000000000001';

const String _second = '01a0f000-0000-7000-8000-000000000002';

const System _system = System.trusted('tests');

const Caller _anyone = AuthenticatedCaller(id: 'ana', role: 'user');

final DateTime _placedAt = DateTime.utc(2026, 10, 17, 9);

Parcel _parcel({String id = _first, String status = 'new', String? notes}) =>
    Parcel(
      id: ParcelId(id),
      status: status,
      notes: notes,
      placedAt: _placedAt,
    );

TableRealtime<Parcel, ParcelWhere> _byId() =>
    TableRealtime<Parcel, ParcelWhere>(
      'parcels',
      table: 'parcels',
      key: 'id',
      primaryKey: const ['id'],
      read: (filter) => parcelTable.where(filter).one(),
      columns: ParcelWhere.new,
      wholeTable: true,
    );

TableRealtime<Parcel, ParcelWhere> _byStatus() =>
    TableRealtime<Parcel, ParcelWhere>(
      'parcels',
      table: 'parcels',
      key: 'status',
      primaryKey: const ['id'],
      read: (filter) => parcelTable.where(filter).one(),
      columns: ParcelWhere.new,
    );

Map<String, Object?> _decoded(RealtimeEvent event) =>
    jsonDecode(event.data) as Map<String, Object?>;

final class _Refusing implements RealtimeTransport {
  _Refusing(this._listener, {required this.refusals});

  final TransportListener _listener;

  int refusals;

  int tries = 0;

  @override
  Future<void> get ready => Future.value();

  @override
  Future<void> publish(String topicId, String payload) async {
    tries++;
    if (refusals-- > 0) throw const Refusal.unavailable('Valkey is down');
    scheduleMicrotask(() => _listener.onMessage(topicId, payload, null));
  }

  @override
  Future<String> publishKept(
    String topicId,
    String payload, {
    required String family,
    required int keep,
  }) => throw UnimplementedError();

  @override
  Future<KeptEvents> keptAfter(
    String family,
    String after, {
    required int limit,
  }) => throw UnimplementedError();

  @override
  Future<void> markGap(String family, {required int keep}) =>
      throw UnimplementedError();

  @override
  Future<void> publishPresence(String topicId, String payload) =>
      throw UnimplementedError();

  @override
  Future<Map<String, String>> presenceOn(String topicId) =>
      throw UnimplementedError();

  @override
  Future<void> holdPresence(
    String topicId,
    Map<String, String> entries, {
    required Duration keep,
  }) => throw UnimplementedError();

  @override
  Future<bool> dropPresence(String topicId, String ref) =>
      throw UnimplementedError();

  @override
  Future<void> close() async {}
}

void main() {
  late LogRecorder log;

  setUp(() {
    log = LogRecorder();
    Logger.configure(sink: log.call);
    RealtimeCapability.useMemory();
  });

  tearDown(Logger.reset);

  group('topics', () {
    test('names the whole table and each value of its key', () {
      final realtime = _byId();
      expect(realtime.topic().id, 'parcels');
      expect(realtime.topic(const ParcelId(_first)).id, 'parcels:$_first');
    });

    test('refuses the whole topic of a table sent by key alone', () {
      expect(_byStatus().topic, throwsArgumentError);
      expect(_byStatus().topic('paid').id, 'parcels:paid');
    });

    test('refuses a name no topic can hold', () {
      expect(
        () => TableRealtime<Parcel, ParcelWhere>(
          'Parcels',
          table: 'parcels',
          key: 'id',
          primaryKey: const ['id'],
          read: (filter) => parcelTable.where(filter).one(),
          columns: ParcelWhere.new,
        ),
        throwsArgumentError,
      );
    });
  });

  group('announce', () {
    test(
      'sends a created row on the whole topic and on its key, encoded once',
      () async {
        final realtime = _byId();
        final whole = (await realtime.events()).first;
        final keyed = (await realtime.events(const ParcelId(_first))).first;
        await realtime.announce(
          CreatedRow(id: 7, at: _placedAt, row: _parcel()),
        );
        final event = await whole;
        expect(event.topicId, 'parcels');
        expect(_decoded(event), {
          'change': 7,
          'kind': 'created',
          'primaryKey': {'id': _first},
          'row': _parcel().toJson(),
        });
        expect((await keyed).data, event.data);
      },
    );

    test(
      'sends an update on the topics of the value before and after',
      () async {
        final realtime = _byStatus();
        final left = (await realtime.events('new')).first;
        final joined = (await realtime.events('paid')).first;
        await realtime.announce(
          UpdatedRow(
            id: 8,
            at: _placedAt,
            before: _parcel(),
            after: _parcel(status: 'paid'),
          ),
        );
        for (final event in [await left, await joined]) {
          expect(_decoded(event)['kind'], 'updated');
          expect(
            (_decoded(event)['row']! as Map<String, Object?>)['status'],
            'paid',
            reason: 'both topics receive the row as it is now',
          );
        }
      },
    );

    test('sends a deleted row as it was', () async {
      final realtime = _byId();
      final keyed = (await realtime.events(const ParcelId(_first))).first;
      await realtime.announce(
        DeletedRow(
          id: 9,
          at: _placedAt,
          row: _parcel(status: 'gone'),
        ),
      );
      final event = _decoded(await keyed);
      expect(event['kind'], 'deleted');
      expect((event['row']! as Map<String, Object?>)['status'], 'gone');
    });

    test('sends a row too large for an event without it', () async {
      final realtime = _byId();
      final whole = (await realtime.events()).first;
      final notes = 'x' * RealtimeCapability.maxEventBytes;
      await realtime.announce(
        CreatedRow(
          id: 7,
          at: _placedAt,
          row: _parcel(notes: notes),
        ),
      );
      expect(_decoded(await whole), {
        'change': 7,
        'kind': 'created',
        'primaryKey': {'id': _first},
      });
    });

    test('skips and logs a value no topic key can hold', () async {
      final realtime = _byStatus();
      final sent = <RealtimeEvent>[];
      final subscription = RealtimeBus.current
          .listen([Topic('parcels')])
          .listen(sent.add);
      addTearDown(subscription.cancel);
      await realtime.announce(
        CreatedRow(
          id: 7,
          at: _placedAt,
          row: _parcel(status: 'in transit'),
        ),
      );
      await pumpEventQueue();
      expect(sent, isEmpty);
      expect(log.entries.single['message'], 'change not announced on its key');
    });

    test('logs, counts and drops an event Valkey never takes', () async {
      Metrics.reset();
      final client = ValkeyClient(ValkeyUrl.parse('valkey://127.0.0.1:1'));
      addTearDown(client.close);
      final bus = RealtimeBus.over(client);
      addTearDown(bus.close);
      RealtimeBus.current = bus;
      await _byId().announce(
        CreatedRow(id: 7, at: _placedAt, row: _parcel()),
      );
      final lost = [
        for (final entry in log.entries)
          if (entry['message'] == 'change not announced') entry,
      ];
      expect(
        [for (final entry in lost) entry['topic']],
        unorderedEquals(['parcels', 'parcels:$_first']),
        reason: 'one line per topic',
      );
      expect(
        {for (final entry in lost) (entry['severity'], entry['attempts'])},
        {('ERROR', TableRealtime.retryWaits.length + 1)},
      );
      expect(
        Metrics.snapshot().render(),
        contains('scribe_realtime_events_lost_total{family="parcels"} 2'),
      );
    });

    test('tries again an event Valkey refused, and sends it once', () async {
      Metrics.reset();
      late _Refusing transport;
      RealtimeBus.current = RealtimeBus.through(
        (listener) => transport = _Refusing(listener, refusals: 2),
      );
      final realtime = _byStatus();
      final sent = <RealtimeEvent>[];
      final subscription = (await realtime.events('new')).listen(sent.add);
      addTearDown(subscription.cancel);
      await realtime.announce(
        CreatedRow(id: 7, at: _placedAt, row: _parcel()),
      );
      await pumpEventQueue();
      expect([for (final event in sent) _decoded(event)['change']], [7]);
      expect(transport.tries, 3);
      expect(
        log.entries.where(
          (entry) => entry['message'] == 'change not announced',
        ),
        isEmpty,
      );
      expect(
        Metrics.snapshot().render(),
        contains(
          'scribe_realtime_event_delay_seconds_count{family="parcels"} 1',
        ),
      );
    });
  });

  group('over Postgres', () {
    setUp(() async {
      await TestDatabase.open();
      Migrations.register('test', [
        Migration('create_parcels', parcelTable.schema.createSql),
      ]);
    });

    tearDown(() async {
      await Reactions.reset();
      await TestDatabase.close();
      Migrations.reset();
    });

    TableRealtime<Parcel, ParcelWhere> watched() {
      final realtime = _byId();
      TableClient<Parcel, ParcelId, ParcelWhere, ParcelUpdate, ParcelDraft>(
        parcelTable.schema,
        read: parcelTable.read,
        write: parcelTable.write,
        columns: parcelTable.columns,
        updates: parcelTable.updates,
        watcher: realtime.announce,
      );
      return realtime;
    }

    Future<List<Row>> sql(String text) =>
        DatabaseCapability.unscopedSql(_system, text);

    Future<int> outbox() async => (await sql(
      'SELECT count(*)::int AS n FROM __trigger_outbox__',
    )).single.get(const Column<int>('n'));

    test(
      'announces each committed write, and none that rolled back',
      () async {
        final realtime = _byId();
        TableClient<Parcel, ParcelId, ParcelWhere, ParcelUpdate, ParcelDraft>(
          parcelTable.schema,
          read: parcelTable.read,
          write: parcelTable.write,
          columns: parcelTable.columns,
          updates: parcelTable.updates,
          watcher: realtime.announce,
        );
        await DatabaseCapability.migrate();
        final sent = <Map<String, Object?>>[];
        final subscription = (await realtime.events()).listen(
          (event) => sent.add(_decoded(event)),
        );
        addTearDown(subscription.cancel);
        await DatabaseCapability.unscopedSql(
          _system,
          "INSERT INTO parcels (id, status) VALUES ('$_first', 'new')",
        );
        await expectLater(
          DatabaseCapability.transaction(() async {
            await DatabaseCapability.unscopedSql(
              _system,
              "INSERT INTO parcels (id, status) VALUES ('$_second', 'new')",
            );
            throw StateError('rolled back');
          }),
          throwsStateError,
        );
        await DatabaseCapability.unscopedSql(_system, 'DELETE FROM parcels');
        while (await Reactions.deliver() > 0) {}
        await pumpEventQueue();
        expect(
          [for (final event in sent) event['kind']],
          [
            'created',
            'deleted',
          ],
        );
        expect([
          for (final event in sent) event['primaryKey'],
        ], everyElement({'id': _first}));
        expect(
          sent.first['change']! as int,
          lessThan(sent.last['change']! as int),
        );
      },
    );

    test(
      'captures no change only it watches while nobody follows the table',
      () async {
        final realtime = watched();
        await DatabaseCapability.migrate();
        await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
        await sql("UPDATE parcels SET status = 'paid'");
        expect(await outbox(), 0, reason: 'no client follows parcels');
        final events = await realtime.events();
        final announced = events.first;
        await sql("UPDATE parcels SET status = 'sent'");
        expect(await outbox(), 1);
        while (await Reactions.deliver() > 0) {}
        expect(_decoded(await announced)['kind'], 'updated');
      },
    );

    test(
      'captures a change a reaction waits for while nobody follows the table',
      () async {
        final created = <CreatedRow<Parcel>>[];
        watched();
        parcelTable.onCreated(created.add);
        await DatabaseCapability.migrate();
        await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
        await sql("UPDATE parcels SET status = 'paid'");
        expect(await outbox(), 1, reason: 'the insert alone has a reaction');
        while (await Reactions.deliver() > 0) {}
        expect(created, hasLength(1));
      },
    );

    test(
      'follows a table once the writes in flight when it started ended',
      () async {
        final realtime = watched();
        await DatabaseCapability.migrate();
        final inserted = Completer<void>();
        final release = Completer<void>();
        final writing = DatabaseCapability.transaction(() async {
          await sql(
            "INSERT INTO parcels (id, status) VALUES ('$_first', 'new')",
          );
          inserted.complete();
          await release.future;
        });
        await inserted.future;
        var followed = false;
        final following = realtime.follow().then((_) => followed = true);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(
          followed,
          isFalse,
          reason: 'the insert in flight read the sequence before the follow',
        );
        release.complete();
        await writing;
        await following;
        expect(followed, isTrue);
      },
    );

    test(
      'keeps a followed table captured past its lease, and stops once nobody follows it',
      () async {
        Reactions.followFor(
          const Duration(seconds: 2),
          renewal: const Duration(milliseconds: 300),
        );
        final realtime = watched();
        await DatabaseCapability.migrate();
        final subscription = (await realtime.events()).listen((_) {});
        await Future<void>.delayed(const Duration(seconds: 3));
        await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
        expect(await outbox(), 1, reason: 'the renewals outlast the lease');
        await subscription.cancel();
        await Future<void>.delayed(const Duration(seconds: 4));
        await sql(
          "INSERT INTO parcels (id, status) VALUES ('$_second', 'new')",
        );
        expect(await outbox(), 1, reason: 'nobody follows parcels any more');
      },
    );

    test(
      'closes the followers of a table whose lease could not be extended',
      () async {
        Reactions.followFor(
          const Duration(seconds: 2),
          renewal: const Duration(milliseconds: 300),
        );
        final realtime = watched();
        await DatabaseCapability.migrate();
        final ended = Completer<void>();
        final subscription = (await realtime.events()).listen(
          (_) {},
          onDone: ended.complete,
        );
        addTearDown(subscription.cancel);
        final release = Completer<void>();
        final locking = DatabaseCapability.transaction(() async {
          await sql('ALTER SEQUENCE __follow_parcels__ INCREMENT 1');
          await release.future;
        });
        await ended.future.timeout(const Duration(seconds: 6));
        expect(
          log.entries.map((entry) => entry['message']),
          contains('follow lapsed'),
        );
        release.complete();
        await locking;
      },
    );

    RealtimeEvent updated(String before, String after) => RealtimeEvent(
      'parcels',
      jsonEncode({
        'change': 5,
        'kind': 'updated',
        'primaryKey': {'id': _first},
        'row': {'id': _first, 'status': after},
        'before': {'id': _first, 'status': before},
      }),
    );

    test(
      'sends a narrowed topic the rows its condition keeps, and left to one leaving it',
      () async {
        var reads = 0;
        final realtime = TableRealtime<Parcel, ParcelWhere>(
          'parcels',
          table: 'parcels',
          key: 'id',
          primaryKey: const ['id'],
          read: (filter) {
            reads++;
            return parcelTable.where(filter).one();
          },
          columns: ParcelWhere.new,
          wholeTable: true,
        );
        await DatabaseCapability.migrate();
        await sql(
          "INSERT INTO parcels (id, status) VALUES ('$_first', 'paid')",
        );
        final fresh = realtime.topic().where((o) => o.status.eq('new'));
        final paid = realtime.topic().where((o) => o.status.eq('paid'));
        const nobody = Caller.anonymous;

        final left = await realtime.view(updated('new', 'paid'), nobody, fresh);
        final stayedOut = await realtime.view(
          updated('paid', 'paid'),
          nobody,
          fresh,
        );
        final event = updated('new', 'paid');
        final kept = await realtime.view(event, nobody, paid);
        final whole = await realtime.view(
          updated('new', 'paid'),
          nobody,
          realtime.topic(),
        );

        expect(_decoded(left!), {
          'change': 5,
          'kind': 'left',
          'primaryKey': {'id': _first},
        });
        expect(
          stayedOut,
          isNull,
          reason: 'the status did not change, so the row was not new before',
        );
        expect(_decoded(kept!)['row'], containsPair('status', 'paid'));
        expect(_decoded(whole!), isNot(contains('before')));
        expect(reads, 3, reason: 'the topic without condition reads nothing');
        await realtime.view(event, _anyone, paid);
        expect(reads, 3, reason: 'one condition reads once per event');
      },
    );

    test(
      'marks a gap among the kept events when the table starts being followed again',
      () async {
        final realtime = TableRealtime<Parcel, ParcelWhere>(
          'kept-parcels',
          table: 'parcels',
          key: 'id',
          primaryKey: const ['id'],
          read: (filter) => parcelTable.where(filter).one(),
          columns: ParcelWhere.new,
          wholeTable: true,
          replay: const Duration(minutes: 1),
        );
        TableClient<Parcel, ParcelId, ParcelWhere, ParcelUpdate, ParcelDraft>(
          parcelTable.schema,
          read: parcelTable.read,
          write: parcelTable.write,
          columns: parcelTable.columns,
          updates: parcelTable.updates,
          watcher: realtime.announce,
        );
        await DatabaseCapability.migrate();
        final kept = <String>[];
        final subscription = RealtimeBus.current
            .listen([realtime.topic()])
            .listen((event) => kept.add(event.id!));
        addTearDown(subscription.cancel);
        await realtime.announce(
          CreatedRow(id: 1, at: _placedAt, row: _parcel()),
        );
        await pumpEventQueue();

        await realtime.follow();

        expect(
          (await RealtimeBus.current.replay(
            'kept-parcels',
            kept.single,
          )).complete,
          isFalse,
          reason: 'nobody followed parcels before, so changes were missed',
        );
        await realtime.announce(
          CreatedRow(
            id: 2,
            at: _placedAt,
            row: _parcel(id: _second),
          ),
        );
        await pumpEventQueue();
        await realtime.follow();
        expect(
          (await RealtimeBus.current.replay(
            'kept-parcels',
            kept.last,
          )).complete,
          isTrue,
          reason: 'the table stayed followed',
        );
      },
    );

    test('refuses a where that holds no condition', () {
      expect(() => _byId().topic().where((o) => o), throwsArgumentError);
    });

    test('follows a table already followed at once', () async {
      final realtime = watched();
      await DatabaseCapability.migrate();
      final subscription = (await realtime.events()).listen((_) {});
      addTearDown(subscription.cancel);
      final release = Completer<void>();
      final writing = DatabaseCapability.transaction(() async {
        await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
        await release.future;
      });
      addTearDown(() async {
        release.complete();
        await writing;
      });
      await pumpEventQueue();
      await realtime.follow().timeout(const Duration(milliseconds: 200));
    });
  });
}
