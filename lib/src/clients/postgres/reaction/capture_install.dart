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

import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/reaction/capture.dart';
import 'package:scribe/src/clients/postgres/reaction/row_operation.dart';
import 'package:scribe/src/clients/postgres/reaction/table_reactions.dart';
import 'package:scribe/src/clients/postgres/reaction/trigger_outbox.dart';
import 'package:scribe/src/clients/postgres/sql/raw/column.dart';
import 'package:scribe/src/clients/postgres/sql/raw/row.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the installation, whose lines carry the scope
/// `trigger:install`.
const Logger _log = Logger('trigger:install');

/// The longest the installation waits for a lock, on a table or on the
/// installation of another instance, before the start-up fails.
///
/// Creating a Postgres trigger locks its table against writes, and a lock
/// that waits behind a long transaction makes every write after it wait
/// too: failing the start is cheaper than stalling the table.
const Duration installLockTimeout = Duration(seconds: 10);

/// How long a table and an operation stay captured after the last instance
/// that reacts to them said so, a day.
///
/// During a rolling deployment, instances of two releases share one
/// database, and neither can tell a reaction the other release added from
/// one it removed. Each instance records the reactions it declares in
/// `__trigger_declared__` when it installs, and again every
/// [declarationRefresh] while it delivers; an installation removes a
/// capture and deletes its waiting changes only once no instance has
/// declared it for this long. A day outlasts any deployment and any
/// outage of the delivery, at the cost of a removed reaction capturing
/// its changes for a day after its last instance stopped, until the next
/// start-up.
const Duration declarationLease = Duration(days: 1);

/// How often a delivering instance records again the reactions it
/// declares, five minutes, well within [declarationLease].
const Duration declarationRefresh = Duration(minutes: 5);

/// Brings the functions and the Postgres triggers of the current schema in
/// line with the reactions declared, by this instance in [declared] and by
/// the instances of any release within [declarationLease]; answers the
/// capture of each of [declared]. [textColumns] names the `numeric`
/// columns of each table, which its capture copies as text.
///
/// The installation only widens what another release may own: the trigger
/// of a table records the operations of [declared] and those still
/// declared elsewhere, and a table only another release watches keeps its
/// trigger and its function as they are. A table and an operation that no
/// instance declared within [declarationLease] lose their capture, and
/// their waiting changes are deleted, with a warning; so does a change
/// whose table and operation no release declares at all.
///
/// Nothing is written to the catalog when it already matches, so a
/// start-up does not lock any watched table. It runs in one transaction,
/// behind an advisory lock, so that instances starting together install
/// once.
///
/// Throws a [StateError] naming the table when it does not exist.
Future<List<Capture>> installCaptures(
  List<TableReactions<Object?>> declared,
  Map<String, List<String>> textColumns,
) => Postgres.transaction(() async {
  await Postgres.internalSql(
    "SET LOCAL lock_timeout = '${installLockTimeout.inMilliseconds}ms'",
  );
  await Postgres.internalSql(
    "SELECT pg_advisory_xact_lock(hashtextextended('trigger:install', 0))",
  );
  final schema = (await Postgres.internalSql(
    'SELECT current_schema() AS schema',
  )).single.get(const Column<String>('schema'));
  await declareReactions(
    reactionKeys(declared),
    reacted: reactedKeys(declared),
  );
  final live = await _liveDeclarations();
  final captures = await _captures(schema, declared, textColumns, live);
  await _createFollowSequences(captures);
  final changed = await _writeFunctions(captures);
  final created = await _writeTriggers(captures);
  final dropped = await _dropStale(
    schema,
    live.captured.keys.toSet(),
    captures,
  );
  final orphans = await TriggerOutbox.deleteUnwatched([
    for (final MapEntry(key: table, value: operations) in live.captured.entries)
      for (final operation in operations) ReactionKey(table, operation),
  ]);
  if (orphans > 0) {
    _log.warning(
      'changes no release reacts to any more, deleted',
      fields: {'changes': orphans},
    );
  }
  if (changed + created + dropped > 0) {
    _log.info(
      'installed',
      fields: {
        'functions_written': changed,
        'triggers_created': created,
        'dropped': dropped,
      },
    );
  }
  return captures;
});

/// The key of each operation of each of [declared].
///
/// ```dart
/// reactionKeys([orderReactions]); // orders:INSERT, orders:DELETE
/// ```
List<ReactionKey> reactionKeys(List<TableReactions<Object?>> declared) => [
  for (final reactions in declared)
    for (final operation in reactions.operations)
      ReactionKey(reactions.table, operation),
];

/// The key of each operation a reaction of the project is declared to on
/// each of [declared], those [reactionKeys] holds beside the ones only
/// watched.
List<ReactionKey> reactedKeys(List<TableReactions<Object?>> declared) => [
  for (final reactions in declared)
    for (final operation in reactions.reacted)
      ReactionKey(reactions.table, operation),
];

/// Records in `__trigger_declared__` that an instance reacts now to each
/// of [keys], with a reaction of the project to those of [reacted] and a
/// watcher alone to the others.
///
/// The installation calls it, and the delivery again every
/// [declarationRefresh], so that the capture of a running instance never
/// reaches the end of its [declarationLease]. `reacted_at` keeps when a
/// release last declared a reaction to the key: an operation no release
/// reacted to within [declarationLease] is captured only while its table
/// is followed. A release that does not know the column leaves it to its
/// default, the time of the insert, and so counts as reacting.
Future<void> declareReactions(
  List<ReactionKey> keys, {
  required List<ReactionKey> reacted,
}) async {
  if (keys.isEmpty) return;
  await Postgres.internalSql(
    'INSERT INTO __trigger_declared__ (table_name, operation, reacted_at) '
    "SELECT split_part(p, ':', 1), split_part(p, ':', 2), "
    r'CASE WHEN p = ANY($2::text[]) THEN now() END '
    r'FROM unnest($1::text[]) AS p '
    'ON CONFLICT (table_name, operation) DO UPDATE SET seen_at = now(), '
    'reacted_at = coalesce(excluded.reacted_at, '
    '__trigger_declared__.reacted_at)',
    [
      [for (final key in keys) key.text],
      [for (final key in reacted) key.text],
    ],
  );
}

/// The operations some instance still captures, by table, and among them
/// those some release still reacts to.
typedef _Live = ({
  Map<String, Set<RowOperation>> captured,
  Map<String, Set<RowOperation>> reacted,
});

/// Forgets the declarations older than [declarationLease], and answers the
/// operations some instance still declares, by table, and those a release
/// reacted to within [declarationLease].
Future<_Live> _liveDeclarations() async {
  await Postgres.internalSql(
    'DELETE FROM __trigger_declared__ WHERE seen_at < now() - '
    "interval '${declarationLease.inSeconds} seconds'",
  );
  final rows = await Postgres.internalSql(
    'SELECT table_name, operation, coalesce(reacted_at > now() - '
    "interval '${declarationLease.inSeconds} seconds', false) AS reacted "
    'FROM __trigger_declared__',
  );
  final captured = <String, Set<RowOperation>>{};
  final reacted = <String, Set<RowOperation>>{};
  for (final row in rows) {
    final table = row.get(const Column<String>('table_name'));
    final operation = RowOperation.fromSql(
      row.get(const Column<String>('operation')),
    );
    captured.putIfAbsent(table, () => {}).add(operation);
    if (row.get(const Column<bool>('reacted'))) {
      reacted.putIfAbsent(table, () => {}).add(operation);
    }
  }
  return (captured: captured, reacted: reacted);
}

/// The capture of each of [declared], checked against the tables of
/// [schema] as the catalog describes them, its `numeric` columns those
/// [textColumns] names for its table, its operations widened by those
/// [live] holds for its table, and captured only while the table is
/// followed for those no release reacts to.
Future<List<Capture>> _captures(
  String schema,
  List<TableReactions<Object?>> declared,
  Map<String, List<String>> textColumns,
  _Live live,
) async {
  final rows = await Postgres.internalSql(
    'SELECT c.relname::text AS table_name FROM pg_class c '
    "WHERE c.relnamespace = current_schema()::regnamespace AND c.relkind IN ('r', 'p') "
    r'AND c.relname = ANY($1::text[])',
    [declared.map((reactions) => reactions.table).toList()],
  );
  final existing = {
    for (final row in rows) row.get(const Column<String>('table_name')),
  };
  for (final reactions in declared) {
    if (!existing.contains(reactions.table)) {
      throw StateError(
        'The table ${reactions.table} of a reaction does not exist.',
      );
    }
  }
  return [
    for (final reactions in declared)
      _captureOf(
        reactions,
        schema: schema,
        textColumns: textColumns[reactions.table] ?? const [],
        live: live,
      ),
  ];
}

/// The capture of [reactions] in [schema], copying [textColumns] as text:
/// the operations of [reactions] and those [live] holds for its table,
/// each captured only while the table is followed unless a release reacts
/// to it.
Capture _captureOf(
  TableReactions<Object?> reactions, {
  required String schema,
  required List<String> textColumns,
  required _Live live,
}) {
  final operations = {
    ...reactions.operations,
    ...?live.captured[reactions.table],
  };
  return Capture(
    reactions,
    schema: schema,
    textColumns: textColumns,
    operations: operations,
    followed: operations.difference({
      ...reactions.reacted,
      ...?live.reacted[reactions.table],
    }),
  );
}

/// Creates the sequence of each of [captures] that captures an operation
/// only while its table is followed, when it does not exist yet.
///
/// A new sequence holds 0, a moment long past, so its table is not
/// followed until a client follows it.
Future<void> _createFollowSequences(List<Capture> captures) async {
  for (final capture in captures) {
    if (capture.followed.isEmpty) continue;
    await Postgres.internalSql(
      'CREATE SEQUENCE IF NOT EXISTS '
      '${SqlIdentifier.quote('${capture.schema}.${capture.followSequence}')} '
      'MINVALUE 0 START 0',
    );
  }
}

/// Writes the function of each of [captures] whose body or settings differ
/// from what the catalog holds, and answers how many it wrote.
Future<int> _writeFunctions(List<Capture> captures) async {
  final rows = await Postgres.internalSql(
    'SELECT p.proname::text AS name, p.prosrc AS source, p.prosecdef AS definer, '
    "coalesce(p.proconfig, '{}') AS settings FROM pg_proc p "
    'WHERE p.pronamespace = current_schema()::regnamespace '
    r"AND p.proname ~ '^__trigger_.+__$'",
  );
  final current = {
    for (final row in rows) row.get(const Column<String>('name')): row,
  };
  var written = 0;
  for (final capture in captures) {
    final row = current[capture.function];
    if (row != null &&
        row.get(const Column<String>('source')) == capture.source &&
        !row.get(const Column<bool>('definer')) &&
        row.get(const Column<List<Object?>>('settings')).join('\n') ==
            Capture.settings.join('\n')) {
      continue;
    }
    await Postgres.internalSql(
      capture.createFunction,
    );
    written++;
  }
  return written;
}

/// Creates the Postgres trigger of each of [captures] that is missing,
/// disabled, of another type or calling another function, and answers how
/// many it created.
Future<int> _writeTriggers(List<Capture> captures) async {
  final current = await _installedTriggers();
  var created = 0;
  for (final capture in captures) {
    final row = current[capture.table];
    if (row != null &&
        row.get(const Column<int>('type')) == capture.rowType &&
        row.get(const Column<String>('enabled')) == 'O' &&
        row.get(const Column<String>('function')) == capture.function) {
      continue;
    }
    final target = SqlIdentifier.quote(
      '${capture.schema}.${capture.table}',
    );
    await Postgres.internalSql(
      'DROP TRIGGER IF EXISTS ${Capture.rowTrigger} ON $target',
    );
    await Postgres.internalSql(
      capture.createTrigger,
    );
    created++;
  }
  return created;
}

/// Drops the Postgres triggers, the functions and the follow sequences of
/// the tables in [schema] that no instance reacts to within
/// [declarationLease], those absent from [watched], and the follow
/// sequence of each of [captures] that no longer reads one; answers how
/// many it dropped.
///
/// The sequence of a table [watched] but absent from [captures] stays: the
/// function another release wrote for it may read it.
Future<int> _dropStale(
  String schema,
  Set<String> watched,
  List<Capture> captures,
) async {
  var dropped = 0;
  for (final table in (await _installedTriggers()).keys) {
    if (watched.contains(table)) continue;
    await Postgres.internalSql(
      'DROP TRIGGER ${Capture.rowTrigger} ON ${SqlIdentifier.quote('$schema.$table')}',
    );
    dropped++;
  }
  final functions = await Postgres.internalSql(
    'SELECT p.proname::text AS name FROM pg_proc p '
    'WHERE p.pronamespace = current_schema()::regnamespace '
    r"AND p.proname ~ '^__trigger_.+__$' AND NOT (p.proname = ANY($1::text[]))",
    [
      [for (final table in watched) '__trigger_${table}__'],
    ],
  );
  for (final row in functions) {
    final name = row.get(const Column<String>('name'));
    await Postgres.internalSql(
      'DROP FUNCTION ${SqlIdentifier.quote('$schema.$name')}()',
    );
    dropped++;
  }
  final kept =
      {
        for (final table in watched) Capture.followSequenceOf(table),
      }..removeAll([
        for (final capture in captures)
          if (capture.followed.isEmpty) capture.followSequence,
      ]);
  final sequences = await Postgres.internalSql(
    'SELECT c.relname::text AS name FROM pg_class c '
    "WHERE c.relnamespace = current_schema()::regnamespace AND c.relkind = 'S' "
    r"AND c.relname ~ '^__follow_.+__$' AND NOT (c.relname = ANY($1::text[]))",
    [kept.toList()],
  );
  for (final row in sequences) {
    final name = row.get(const Column<String>('name'));
    await Postgres.internalSql(
      'DROP SEQUENCE ${SqlIdentifier.quote('$schema.$name')}',
    );
    dropped++;
  }
  return dropped;
}

/// The Postgres triggers of the reactions in the current schema, by table,
/// leaving out the copies Postgres makes on each partition.
Future<Map<String, Row>> _installedTriggers() async {
  final rows = await Postgres.internalSql(
    'SELECT t.tgname::text AS name, c.relname::text AS table_name, '
    't.tgtype::int AS type, t.tgenabled::text AS enabled, p.proname::text AS function '
    'FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_proc p ON p.oid = t.tgfoid '
    'WHERE NOT t.tgisinternal AND t.tgparentid = 0 '
    'AND c.relnamespace = current_schema()::regnamespace '
    "AND t.tgname = '${Capture.rowTrigger}'",
  );
  return {
    for (final row in rows) row.get(const Column<String>('table_name')): row,
  };
}
