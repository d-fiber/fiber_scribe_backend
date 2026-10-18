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

/// The realtime of a table: each change of its rows sent to the clients
/// that follow it.
library;

import 'dart:async';
import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_bus.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_event.dart';
import 'package:scribe/src/capabilities/shared/realtime/topic.dart';
import 'package:scribe/src/capabilities/storage/database/realtime/caller_reads.dart';
import 'package:scribe/src/capabilities/storage/database/realtime/table_topic.dart';
import 'package:scribe/src/clients/postgres/reaction/reactions.dart';
import 'package:scribe/src/clients/postgres/reaction/row_change.dart';
import 'package:scribe/src/clients/postgres/sql/sql_statement.dart';
import 'package:scribe/src/clients/postgres/table/condition/condition.dart';
import 'package:scribe/src/clients/postgres/table/field/field.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/process/metrics/metrics.dart';
import 'package:scribe/src/types/models/json_model.dart';
import 'package:scribe/src/types/scope/caller.dart';

/// The logger of the realtime of the tables, whose lines carry the scope
/// `realtime`.
const Logger _log = Logger('realtime');

/// The changes of the table named [name] in its topics, sent to every
/// client that follows one, on any instance.
///
/// A route that publishes by hand after each write forgets the writes made
/// elsewhere, by a webhook, a cron or `unscopedSql`, and announces a write
/// whose transaction then rolls back. A table declared `..realtime()` is
/// announced from the outbox of its reactions instead: Postgres captures
/// each change in the transaction of its write, and the delivery hands it
/// here once it commits, whatever code made it, so a committed write is
/// never missed and a rolled back one is never seen.
///
/// Each change is one event, `{"change": 812, "kind": "updated",
/// "primaryKey": {"id": "..."}, "row": {...}}`: the number of the change,
/// `created`, `updated` or `deleted`, the key of the row, and the row as
/// `toJson` writes it, after a deletion the row as it was, the secret
/// columns left out. An event over `RealtimeBus.maxEventBytes` with its row
/// goes without it, and the client reads the row from a route. The
/// delivery may hand a change twice and out of order, so a client keeps,
/// for each row, the event of the highest change, and ignores one below
/// it.
///
/// A table [perCaller], one with an owner, groups, access rules or columns
/// only some callers read, sends no row through Valkey: its event carries
/// the number, the kind and the key, and each instance reads the row again
/// under the rights of each caller that follows it ([CallerReads]), as
/// that caller's own request would, at the moment of the event. A caller
/// receives the row as it reads it, its columns limited to some callers
/// filled only when it is one of them; an update of a row it no longer
/// reads, moved to another owner or another key, comes as `left`, with
/// the key alone; a creation it cannot read comes as nothing; a deletion
/// comes with the key alone, since the row is gone. The right to follow
/// the topic itself stays the `Subscription`'s to check.
///
/// The topics are [name] itself when [wholeTable], and `<name>:<value>`
/// for the value of the column [key] of the row: an update that moves the
/// row from one value to another is sent on both, so the followers of the
/// old value see it leave. A row whose [key] is null, or whose value no
/// topic key can hold, is sent on [name] alone, or nowhere. An event that
/// Valkey does not take is tried again after each of [retryWaits], a
/// little over a second in all, then written to the log as an error,
/// counted in `scribe_realtime_events_lost_total` and dropped. It is not
/// handed back to the outbox: tried again ten seconds later, it would
/// reach a client that read the row from a route since, with no change
/// number to tell the older from the newer. When the subscription of an
/// instance breaks, its sockets close with 4503 and their clients read the
/// state again. The time from the start of the transaction of a change to
/// its event is `scribe_realtime_event_delay_seconds`.
///
/// A change that no reaction of the project waits for is captured only
/// while some client follows a topic of the table, so a table nobody
/// follows costs its writes nothing: a socket that follows one of its
/// topics waits, before it opens, for the capture to copy every change
/// ([follow]), and the capture stops two minutes after the last follower
/// left.
///
/// The generator of `scribe_cli` writes one for each table declared
/// `..realtime()`, passes [announce] to its `TableClient`, and gives the
/// table `topic` and `events`, which a `Subscription` returns and a test
/// listens to:
///
/// ```dart
/// final todoRealtime = TableRealtime<Todo, TodoWhere>(
///   'todos',
///   table: 'todos',
///   key: 'id',
///   primaryKey: const ['id'],
///   read: (filter) => todoTable.where(filter).one(),
///   wholeTable: true,
/// );
///
/// // in a Subscription
/// List<Topic> send(SendContext context) =>
///     [Database.todos.topic(TodoId(context.param('id')))];
/// ```
final class TableRealtime<T extends JsonModel, W extends Where<W>> {
  /// The realtime of the Postgres table [table] whose topics are named
  /// [name], keyed by the column [key], whose rows are identified by the
  /// columns [primaryKey] and read again by [read].
  ///
  /// It makes [follow] what a socket following one of its topics waits for
  /// before it opens (`RealtimeBus.prepareWith`), and, when [perCaller],
  /// the read of the row under the rights of each follower how a socket
  /// shows its events (`RealtimeBus.viewWith`).
  ///
  /// Throws an [ArgumentError] when [name] is not lower-case letters,
  /// digits and dashes, up to 64 characters.
  TableRealtime(
    this.name, {
    required this.table,
    required this.key,
    required this.primaryKey,
    required this.read,
    required this.columns,
    this.wholeTable = false,
    this.perCaller = false,
    this.replay,
  }) {
    Topic.checkName(name);
    RealtimeBus.prepareWith(name, follow);
    RealtimeBus.viewWith(name, view);
    if (replay case final keep?) RealtimeBus.keepFor(name, keep);
  }

  /// The name of the topics of the table, such as `todos`: the function
  /// that declares it, in kebab case.
  final String name;

  /// The name of the table in Postgres, such as `todos`, whose capture
  /// [follow] keeps on.
  final String table;

  /// The column, as `toJson` names it, whose value keys the topics of a
  /// row, such as `id` or `todo_id`.
  final String key;

  /// The columns of the key of the table, as `toJson` names them, which
  /// each event carries.
  final List<String> primaryKey;

  /// Whether every change is also sent on the topic [name] itself, for a
  /// table whose rows every caller reads.
  final bool wholeTable;

  /// Whether the rows of the table are read again under the rights of each
  /// follower, for a table whose rows not every caller reads.
  final bool perCaller;

  /// The read of the row the conditions of a filter keep, under the rights
  /// of the current request: the `where(...).one()` of the table.
  final Future<T?> Function(Filter<W> filter) read;

  /// What gives a fresh [W] of the table to write a condition on, its
  /// `Where` constructor.
  final W Function() columns;

  /// How long the events of the table are kept, so that a client that
  /// connects again receives the changes it missed rather than reading
  /// the state again; null to keep none.
  ///
  /// A change made while no instance followed the table was not captured,
  /// so the first follow after such a time marks a gap, and a replay from
  /// before it tells its client to read the state again.
  final Duration? replay;

  /// The event each caller key sees of an event of the bus, shared by the
  /// sockets of one caller.
  final Expando<Map<String, Future<RealtimeEvent?>>> _seen = Expando();

  /// The waits before each new try of an event Valkey did not take: 50,
  /// 200 and 800 milliseconds, a little over a second in all.
  ///
  /// A blip of Valkey, a failover or a full connection, passes in that
  /// time, and an event a second late is still one the client orders by
  /// its change number; longer, the delivery would hold every other change
  /// of its batch back.
  static const List<Duration> retryWaits = [
    Duration(milliseconds: 50),
    Duration(milliseconds: 200),
    Duration(milliseconds: 800),
  ];

  /// The topic of every change of the table, or of those whose [key] holds
  /// [value] when given, such as `todos:7` for the value `7`.
  ///
  /// Throws an [ArgumentError] without [value] when the table is not sent
  /// whole, and when [value] is not letters, digits, `_`, `.`, `@` and `-`,
  /// up to 128 characters.
  ///
  /// The topic is a [TableTopic], which [TableTopic.where] narrows to the
  /// rows of a condition.
  TableTopic<W> topic([Object? value]) {
    if (value != null) return TableTopic(name, '$value', columns: columns);
    if (!wholeTable) {
      throw ArgumentError.value(
        name,
        'value',
        'The changes of $name are sent by its $key alone',
      );
    }
    return TableTopic(name, null, columns: columns);
  }

  /// The events of the [topic] of [value], once every change of the table
  /// is captured, each with its data encoded as JSON; for a test that
  /// checks what a write announced.
  ///
  /// The future completes once the table is followed, as a socket opens
  /// only then, so a write made after it is announced.
  ///
  /// ```dart
  /// final announced = (await Database.todos.events(todo.id)).first;
  /// ```
  Future<Stream<RealtimeEvent>> events([Object? value]) async {
    final followed = RealtimeBus.current.listen([topic(value)]);
    await follow();
    return followed;
  }

  /// The events of the [topic] of [value] as a socket of [caller] receives
  /// them, once every change of the table is captured; for a test that
  /// checks what a caller sees.
  ///
  /// ```dart
  /// final seen = (await todoRealtime.eventsSeenBy(bob, todo.id)).first;
  /// ```
  Future<Stream<RealtimeEvent>> eventsSeenBy(
    Caller caller, [
    Object? value,
  ]) async {
    final followed = topic(value);
    final events = await this.events(value);
    return events
        .asyncMap((event) => view(event, caller, followed))
        .where((event) => event != null)
        .cast<RealtimeEvent>();
  }

  /// The event [caller] sees of [event], on its [topic]; null to send
  /// nothing.
  ///
  /// On a topic narrowed by [TableTopic.where], or on a table [perCaller],
  /// the row is read again, under the rights of [caller] for the latter,
  /// with the condition of the topic: a row read arrives with its kind and
  /// as [caller] reads it, an update of a row no longer read as `left` with
  /// the key alone, a creation not read as nothing, and a deletion with the
  /// key alone, and with the row as it was on a table every caller reads.
  /// An update of a table every caller reads whose columns read by the
  /// condition did not change is not told to a topic whose condition the
  /// row does not meet, since the row was not on it before either. On a
  /// topic of a table every caller reads without a condition, the event
  /// goes as it was published, without the row before.
  ///
  /// The views of one event are shared by the sockets of one caller key
  /// and one condition, and the reads of one event run together in one
  /// transaction ([CallerReads]). An event that is not one this table
  /// published, which only whoever can publish on Valkey could send, is
  /// logged and dropped.
  ///
  /// Throws what Postgres throws when the row cannot be read.
  @internal
  Future<RealtimeEvent?> view(
    RealtimeEvent event,
    Caller caller,
    Topic topic,
  ) {
    final filter = topic is TableTopic<W> ? topic.filter : null;
    final conditions = filter == null
        ? const <Condition>[]
        : filter(columns()).conditions;
    final seen = _seen[event] ??= {};
    final reader = perCaller ? CallerReads.keyOf(caller) : '*';
    return seen['$reader ${_conditionKey(conditions)}'] ??= _viewFor(
      event,
      caller,
      filter,
      conditions,
    );
  }

  /// The event [caller] sees of [event] through [filter], whose conditions
  /// are [conditions], read for it.
  Future<RealtimeEvent?> _viewFor(
    RealtimeEvent event,
    Caller caller,
    Filter<W>? filter,
    List<Condition> conditions,
  ) async {
    final published = _decoded(event.data);
    if (published case {
      'change': final int change,
      'kind': final String kind,
      'primaryKey': final Map<String, Object?> key,
    } when key.keys.toSet().containsAll(primaryKey)) {
      final row = published['row'];
      if (!perCaller && conditions.isEmpty) {
        return published.containsKey('before')
            ? RealtimeEvent(event.topicId, _shown(change, kind, key, row))
            : event;
      }
      if (kind == 'deleted') {
        return RealtimeEvent(
          event.topicId,
          _shown(change, kind, key, perCaller ? null : row),
        );
      }
      final read = await CallerReads.read(
        perCaller ? caller : Caller.anonymous,
        () => this.read((o) => _matchingKey(filter?.call(o) ?? o, key)),
      );
      if (read != null) {
        return RealtimeEvent(
          event.topicId,
          _withRow(change, kind, key, read.toJson()),
        );
      }
      if (kind != 'updated' ||
          (!perCaller && _stayedOut(conditions, published['before'], row))) {
        return null;
      }
      return RealtimeEvent(event.topicId, _head(change, 'left', key));
    }
    _log.warning(
      'event dropped, it is not a change of the table',
      fields: {'topic': event.topicId},
    );
    return null;
  }

  /// Whether an update from [before] to [after] left unchanged every
  /// column [conditions] read, so that a row they do not hold for now did
  /// not hold before either; false when a row is missing, too large for
  /// the event, or a condition reads more than columns.
  static bool _stayedOut(
    List<Condition> conditions,
    Object? before,
    Object? after,
  ) {
    if (before is! Map<String, Object?> || after is! Map<String, Object?>) {
      return false;
    }
    final read = columnsRead(Conjunction(conditions));
    if (read == null) return false;
    for (final column in read) {
      if (!before.containsKey(column) && !after.containsKey(column)) {
        return false;
      }
      if (jsonEncode(before[column]) != jsonEncode(after[column])) return false;
    }
    return true;
  }

  /// The text and the values of [conditions] as SQL, which tells two
  /// topics of one condition apart from two of another.
  static String _conditionKey(List<Condition> conditions) {
    if (conditions.isEmpty) return '';
    final statement = SqlStatement();
    Conjunction(conditions).writeTo(statement);
    return '${statement.text} ${statement.parameters}';
  }

  /// [data] read as JSON, or null when it is not.
  static Object? _decoded(String data) {
    try {
      return jsonDecode(data);
    } on FormatException {
      return null;
    }
  }

  /// [o] narrowed to the row whose primary key is [key], as an event
  /// carries it.
  W _matchingKey(W o, Map<String, Object?> key) {
    for (final column in primaryKey) {
      o.addCondition(
        Comparison(column, ComparisonOperator.equal, key[column]),
      );
    }
    return o;
  }

  /// Makes the capture of the table copy every change from the moment the
  /// returned future completes, and keeps it so while a client of this
  /// instance follows one of its topics.
  ///
  /// A socket that follows a topic of the table awaits it before its
  /// `open` frame. When the capture could not be kept on, the sockets of
  /// the table close with 4503, and their clients follow it again.
  ///
  /// Throws what Postgres throws when the follow cannot be recorded.
  ///
  /// When no instance followed the table until now, and its events are kept
  /// for a [replay], it marks a gap among them, since the changes of that
  /// time were never captured.
  Future<void> follow() async {
    final whole = await Reactions.follow(
      table,
      stillFollowed: () => RealtimeBus.current.follows(name),
      onLapse: () => RealtimeBus.current.endFollowersOf(name),
    );
    if (!whole) await RealtimeBus.current.markGap(name);
  }

  /// Sends [change] on the topics of its row, the row before it as well
  /// for an update.
  ///
  /// The generated `TableClient` runs it as the watcher of its table, from
  /// the delivery of its reactions. It never throws: an event Valkey does
  /// not take after [retryWaits] is logged, counted and dropped.
  @internal
  Future<void> announce(RowChange<T> change) async {
    final (kind, rows) = switch (change) {
      CreatedRow(:final row) => ('created', [row]),
      UpdatedRow(:final before, :final after) => ('updated', [before, after]),
      DeletedRow(:final row) => ('deleted', [row]),
    };
    final row = rows.last.toJson();
    final topics = {
      if (wholeTable) Topic(name),
      for (final each in rows) ?_keyTopic(each.toJson(), change),
    };
    if (topics.isEmpty) return;
    final key = {for (final column in primaryKey) column: row[column]};
    final payload = perCaller
        ? _head(change.id, kind, key)
        : _published(
            change.id,
            kind,
            key,
            row,
            before: change is UpdatedRow<T> ? change.before.toJson() : null,
          );
    await Future.wait([
      for (final topic in topics) _publish(topic, payload, change),
    ]);
  }

  /// The topic of the value [row] holds in [key], or null when it holds
  /// none or one no topic key can hold, which is logged.
  Topic? _keyTopic(Map<String, Object?> row, RowChange<T> change) {
    final value = row[key];
    if (value == null) return null;
    if (Topic.isKey('$value')) return Topic(name, '$value');
    _log.warning(
      'change not announced on its key',
      fields: {'topic': name, 'change': change.id, 'column': key},
    );
    return null;
  }

  /// The event the bus carries of the change numbered [id], of [kind], to
  /// [row] of the primary key [key], from [before] for an update: with
  /// both rows, which lets a view tell a row that stayed out of a
  /// condition, or with [row] alone, or with the key alone, the first that
  /// fits `RealtimeBus.maxEventBytes`.
  static String _published(
    int id,
    String kind,
    Map<String, Object?> key,
    Map<String, Object?> row, {
    Map<String, Object?>? before,
  }) {
    if (before != null) {
      final both = jsonEncode({
        'change': id,
        'kind': kind,
        'primaryKey': key,
        'row': row,
        'before': before,
      });
      if (utf8.encode(both).length <= RealtimeBus.maxEventBytes) return both;
    }
    return _withRow(id, kind, key, row);
  }

  /// The event a client receives of the change numbered [id], of [kind],
  /// to the row of the primary key [key]: with [row] when it is one, with
  /// the key alone otherwise.
  static String _shown(
    int id,
    String kind,
    Map<String, Object?> key,
    Object? row,
  ) => row is Map<String, Object?>
      ? _withRow(id, kind, key, row)
      : _head(id, kind, key);

  /// The event of the change numbered [id], of [kind], to the row of the
  /// primary key [key], without the row.
  static String _head(int id, String kind, Map<String, Object?> key) =>
      jsonEncode({'change': id, 'kind': kind, 'primaryKey': key});

  /// The event of the change numbered [id], of [kind], to [row] of the
  /// primary key [key]: with the row, or without it past
  /// `RealtimeBus.maxEventBytes`.
  static String _withRow(
    int id,
    String kind,
    Map<String, Object?> key,
    Map<String, Object?> row,
  ) {
    final whole = jsonEncode({
      'change': id,
      'kind': kind,
      'primaryKey': key,
      'row': row,
    });
    if (utf8.encode(whole).length <= RealtimeBus.maxEventBytes) return whole;
    return _head(id, kind, key);
  }

  /// Sends [payload] on [topic], trying again after each of [retryWaits],
  /// and logs and counts the event instead of throwing when the bus never
  /// takes it.
  Future<void> _publish(
    Topic topic,
    String payload,
    RowChange<T> change,
  ) async {
    for (var attempt = 0; ; attempt++) {
      try {
        await RealtimeBus.current.publishEncoded(topic, payload);
        _delays.observe(
          DateTime.now().difference(change.at).inMicroseconds /
              Duration.microsecondsPerSecond,
          [name],
        );
        return;
      } on Object catch (error) {
        if (attempt == retryWaits.length) {
          _lost.add([name]);
          _log.error(
            'change not announced',
            fields: {
              'topic': topic.id,
              'change': change.id,
              'attempts': attempt + 1,
              'reason': '$error',
            },
          );
          return;
        }
        await Future<void>.delayed(retryWaits[attempt]);
      }
    }
  }

  /// The events Valkey never took, by family of topics.
  static Counter get _lost => Metrics.counter(
    'scribe_realtime_events_lost_total',
    help: 'Events of a realtime table dropped after Valkey refused them.',
    labels: ['family'],
  );

  /// The time from the start of the transaction of a change to its event,
  /// in seconds, by family of topics.
  static Histogram get _delays => Metrics.histogram(
    'scribe_realtime_event_delay_seconds',
    help:
        'Time from the start of the transaction of a change to its '
        'realtime event, in seconds.',
    labels: ['family'],
  );
}
