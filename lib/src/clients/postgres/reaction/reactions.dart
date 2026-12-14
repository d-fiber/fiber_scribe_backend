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

import 'package:engine/kit.dart' show OnChange, TableSchema;
import 'package:meta/meta.dart';
import 'package:scribe/src/clients/postgres/connection/transaction.dart';
import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/reaction/capture.dart';
import 'package:scribe/src/clients/postgres/reaction/capture_install.dart';
import 'package:scribe/src/clients/postgres/reaction/change_backlog.dart';
import 'package:scribe/src/clients/postgres/reaction/row_operation.dart';
import 'package:scribe/src/clients/postgres/reaction/table_reactions.dart';
import 'package:scribe/src/clients/postgres/reaction/trigger_outbox.dart';
import 'package:scribe/src/clients/postgres/sql/raw/column.dart';
import 'package:scribe/src/clients/postgres/sql/raw/row.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/backoff.dart';

part 'claimed_change.dart';
part 'delivery_loop.dart';
part 'table_follows.dart';

/// The logger of the reactions, whose lines carry the scope `trigger`.
const Logger _log = Logger('trigger');

/// The reactions of the server to the changes of its tables, and the
/// delivery that runs them from the outbox.
///
/// A reaction must not be lost when the server stops between a write and
/// its follow-up, and must not run for a write that rolled back. Postgres
/// captures each change in the same transaction as the write, into
/// `__trigger_outbox__`, so a change exists exactly when its write commits,
/// whatever code made it; the outbox, not memory nor a broker, is the only
/// place a change waits. Delivering straight from it keeps one place and
/// one hop, on Postgres alone, which travels with a dump.
///
/// Each instance claims a batch of due changes with `FOR UPDATE SKIP
/// LOCKED`, so two instances never take the same one, runs their reactions
/// together, deletes each change whose reaction succeeds, and gives a
/// failed one another attempt later, waiting [firstRetry] then twice as
/// long each time up to [maxRetry]. After [maxAttempts] the change is
/// marked failed and waits for [retryFailed]. A claim lasts [claimLease],
/// so a change whose instance stopped mid-reaction runs again elsewhere: a
/// reaction may run twice, and keys on the number of its change. An
/// instance claims only the changes it declares a reaction for, so during a
/// deployment the changes only the new release reacts to wait for it; and
/// an instance never removes the capture, nor the waiting changes, of a
/// reaction another release declared within `declarationLease`, so an
/// instance of the old release starting late deletes nothing of the new
/// one.
///
/// This class keeps the reactions declared and the facade the database
/// calls; the statements on the outbox are `TriggerOutbox`, the run of one
/// claimed change is [_ClaimedChange], and the loop is [_DeliveryLoop].
///
/// A table declares its reactions, `Postgres.migrate` installs them and
/// the lifecycle runs the delivery:
///
/// ```dart
/// orderTable.onCreated((change) => receipts.push(Receipt(change.row.id)));
/// await Postgres.migrate();   // installs the Postgres triggers
/// ```
abstract final class Reactions {
  /// What this class holds between calls, in one object, so that
  /// [reset] forgets all of it at once.
  static _ReactionState _state = _ReactionState();

  /// The delivery loop, which [start] and [stop] drive.
  static final _DeliveryLoop _loop = _DeliveryLoop(deliver);

  /// The longest table name a reaction watches, so that its function,
  /// `__trigger_<table>__`, fits the 63 bytes of a Postgres name.
  static const int _longestTable = 51;

  /// The longest a change waits in the outbox when the delivery is idle
  /// and nothing woke it: the delay of a change written outside the
  /// server, since a write of the server wakes the delivery at its commit
  /// ([written]).
  static const Duration interval = Duration(milliseconds: 500);

  /// The longest the delivery waits after it failed several turns in a
  /// row, the wait doubling from [interval] at each failure.
  static const Duration maxInterval = Duration(seconds: 30);

  /// How many changes one turn claims; a full batch makes the delivery
  /// take the next one at once.
  static const int batchSize = 50;

  /// How long a claimed change is held by the instance that claimed it.
  static const Duration claimLease = Duration(minutes: 15);

  /// How many times a reaction runs before its change is marked failed.
  static const int maxAttempts = 6;

  /// The wait after the first failed attempt.
  static const Duration firstRetry = Duration(seconds: 10);

  /// The longest wait between two attempts.
  static const Duration maxRetry = Duration(minutes: 10);

  /// The wait after each failed attempt of a reaction, from [firstRetry] up
  /// to [maxRetry].
  static const Backoff _retryBackoff = Backoff(firstRetry, max: maxRetry);

  /// The count past which [backlog] stops counting.
  static const int backlogCountLimit = 100000;

  /// The reactions of the table [table], whose [schema] it reads and
  /// whose rows [read] reads, declared at its first reaction or watcher; a
  /// table calls it from `onCreated`, `onUpdated` and `onDeleted`, and when
  /// it is built with a watcher.
  ///
  /// Throws an [ArgumentError] for a view, which Postgres fires no row
  /// trigger on, a table of the server, whose name starts with `__`, or a
  /// table whose name is longer than 51 characters.
  @internal
  static TableReactions<T> of<T>(
    String table,
    TableSchema schema,
    T Function(Map<String, Object?> json) read,
    List<String> textColumns,
  ) {
    final existing = _state.declared[table];
    if (existing != null) return existing as TableReactions<T>;
    if (schema.view != null) {
      throw ArgumentError.value(
        table,
        'table',
        'is a view, which no change reaches',
      );
    }
    if (table.contains('.') ||
        !SqlIdentifier.isValid(table) ||
        table.length > _longestTable ||
        table.startsWith('__')) {
      throw ArgumentError.value(
        table,
        'table',
        'must be a table of the project, whose name is at most 51 characters',
      );
    }
    final reactions = TableReactions<T>(table, read);
    _state.declared[table] = reactions;
    _state.textColumns[table] = textColumns;
    _state.parents[table] = _reachingParents(schema);
    return reactions;
  }

  /// The tables [schema] references by a key whose delete or update
  /// changes the rows of [schema], so that a write on them may put a
  /// change of [schema] in the outbox.
  static Set<String> _reachingParents(TableSchema schema) {
    bool reaches(OnChange action) =>
        action != OnChange.noAction && action != OnChange.restrict;
    return {
      for (final column in schema.columns)
        if (column.references case final key?
            when reaches(key.onDelete) || reaches(key.onUpdate))
          key.table,
      for (final key in schema.foreignKeys)
        if (reaches(key.onDelete) || reaches(key.onUpdate)) key.table,
    };
  }

  /// Writes the function and the Postgres trigger of every table with a
  /// reaction, records the reactions of this instance as declared, drops
  /// the captures and the changes no release declared within
  /// `declarationLease`, and refuses any reaction added from now on.
  ///
  /// `Postgres.migrate` runs it once the tables exist. It writes nothing
  /// when the database already matches, so a start-up does not lock the
  /// watched tables.
  ///
  /// Throws a [StateError] naming the table when it does not exist.
  @internal
  static Future<void> install() async {
    final declared = [
      for (final reactions in _state.declared.values)
        if (reactions.operations.isNotEmpty) reactions,
    ];
    final captures = await installCaptures(declared, _state.textColumns);
    for (final reactions in _state.declared.values) {
      reactions.seal();
    }
    _state.claimed = reactionKeys([
      for (final capture in captures) capture.reactions,
    ]);
    _state.settled = [
      for (final capture in captures)
        for (final operation in capture.reactions.operations)
          if (!capture.reactions.reacted.contains(operation))
            ReactionKey(capture.table, operation),
    ];
    _state.reacted = reactedKeys([
      for (final capture in captures) capture.reactions,
    ]);
    _state.followable = {
      for (final capture in captures)
        if (capture.followed.isNotEmpty) capture.table,
    };
    _state.wakers = {
      for (final capture in captures) ...{
        capture.table,
        ...?_state.parents[capture.table],
      },
    };
    _state.declaredAt = DateTime.now();
  }

  /// Wakes the delivery once the write just made on [table], or by raw
  /// SQL on a table not known when null, commits, when that write may have
  /// put a change in the outbox.
  ///
  /// The delivery otherwise sleeps up to [interval] between two turns, and
  /// a change waits that long for its reaction and its realtime event.
  /// Woken, the instance that wrote delivers the change as soon as others
  /// can read it, without `NOTIFY`, whose lock at commit would serialize
  /// every write on a watched table. A write may change a watched table
  /// without naming it, through a key that cascades, so a table that one
  /// of them references by such a key wakes it too, and raw SQL wakes it
  /// whatever its table. Inside a transaction it wakes once the outermost
  /// commits, since the change is invisible before, and never for one that
  /// rolls back. A write made outside the server, by `psql` or another
  /// program, still waits up to [interval].
  ///
  /// The tables call it after each write that succeeded, and
  /// `Postgres.unscopedSql` after each statement that is not a `SELECT`:
  ///
  /// ```dart
  /// Reactions.written('todos'); // the delivery takes a turn once committed
  /// ```
  @internal
  static void written(String? table) {
    if (_state.wakers.isEmpty ||
        (table != null && !_state.wakers.contains(table))) {
      return;
    }
    final transaction = ZoneTransaction.current;
    if (transaction == null) {
      wake();
    } else {
      transaction.whenCommitted(wake);
    }
  }

  /// Takes the next turn of the delivery now, or right after the one
  /// running; does nothing while the delivery is stopped.
  @internal
  static void wake() => _loop.wake();

  /// Makes the capture of [table] copy every change once the returned
  /// future completes, and keeps it so while [stillFollowed] says a client
  /// of this instance follows the table; [onLapse] runs when this instance
  /// could not keep it so.
  ///
  /// An operation only the realtime of a table watches is captured only
  /// while some instance follows the table, so a table nobody follows
  /// costs its writes nothing. The realtime of a table calls it before a
  /// socket that follows one of its topics opens. It completes at once
  /// for a table already followed, and for one every change of which a
  /// reaction of the project waits for; the first follow of a table waits
  /// for the writes in flight, five seconds at most.
  ///
  /// Answers whether the capture copied every change already, false when
  /// no instance followed the table until now.
  ///
  /// Throws what Postgres throws when the follow cannot be recorded.
  ///
  /// ```dart
  /// await Reactions.follow(
  ///   'todos',
  ///   stillFollowed: () => bus.follows('todos'),
  ///   onLapse: () => bus.endFollowersOf('todos'),
  /// );
  /// ```
  @internal
  static Future<bool> follow(
    String table, {
    required bool Function() stillFollowed,
    required void Function() onLapse,
  }) => _state.follows.follow(
    table,
    stillFollowed: stillFollowed,
    onLapse: onLapse,
  );

  /// Claims a batch of due changes, runs their reactions, deletes in one
  /// statement those whose reaction succeeded, and answers how many it
  /// claimed.
  ///
  /// A change is due when it is not failed, its next attempt has come and no
  /// live claim holds it, and this instance installed a reaction for its table
  /// and operation. A change only a watcher is told of is deleted by the claim
  /// itself, and told once: an instance that stops between the two loses it, as
  /// the realtime loses an event Valkey refuses. Every `declarationRefresh`, it
  /// first records again that this instance reacts to them, so that no other
  /// instance removes their capture while this one runs.
  @internal
  static Future<int> deliver() async {
    if (_state.claimed.isEmpty) return 0;
    final declaredAt = _state.declaredAt;
    if (declaredAt == null ||
        DateTime.now().difference(declaredAt) >= declarationRefresh) {
      await declareReactions(_state.claimed, reacted: _state.reacted);
      _state.declaredAt = DateTime.now();
    }
    final rows = await TriggerOutbox.claim(
      _state.claimed,
      settled: _state.settled,
      lease: claimLease,
      limit: batchSize,
    );
    final changes = [for (final row in rows) _ClaimedChange.of(row)];
    final succeeded = await Future.wait([
      for (final change in changes) change.run(_state.declared),
    ]);
    await TriggerOutbox.deleteAll([
      for (final (index, change) in changes.indexed)
        if (succeeded[index] && !change.settled) change.id,
    ]);
    return rows.length;
  }

  /// How many changes wait, since when, and how many failed.
  static Future<ChangeBacklog> backlog() =>
      TriggerOutbox.backlog(countLimit: backlogCountLimit);

  /// Gives every failed change its attempts again, and answers how many.
  static Future<int> retryFailed() async {
    final retried = await TriggerOutbox.retryFailed();
    if (retried > 0) {
      _log.info('failed changes tried again', fields: {'changes': retried});
    }
    return retried;
  }

  /// The wait after the [attempt]th failed attempt: [firstRetry], doubled
  /// at each attempt, up to [maxRetry].
  ///
  /// ```dart
  /// Reactions.retryDelay(1); // 10 seconds
  /// Reactions.retryDelay(3); // 40 seconds
  /// ```
  static Duration retryDelay(int attempt) => _retryBackoff.after(attempt);

  /// Starts the delivery loop, once the reactions are installed; does
  /// nothing when it runs already.
  @internal
  static void start() => _loop.start();

  /// Stops the delivery loop, letting the reactions in flight finish, and
  /// stops extending the follows of the tables.
  @internal
  static Future<void> stop() {
    _state.follows.stop();
    return _loop.stop();
  }

  /// Follows the tables [lease] ahead, extended every [renewal], instead of
  /// two minutes and thirty seconds, for a test that watches a follow end.
  @visibleForTesting
  static void followFor(Duration lease, {required Duration renewal}) {
    _state.follows.stop();
    _state.follows = _TableFollows(lease: lease, renewal: renewal);
  }

  /// Forgets every reaction and stops the delivery, for tests.
  @visibleForTesting
  static Future<void> reset() async {
    await stop();
    _state = _ReactionState();
  }
}

/// What [Reactions] holds between calls: the reactions declared, what the
/// last declaration settled, and the follows of the tables.
final class _ReactionState {
  /// The reactions declared, by table.
  final Map<String, TableReactions<Object?>> declared = {};

  /// The `numeric` columns of each table declared, which its capture
  /// copies as text.
  final Map<String, List<String>> textColumns = {};

  /// The tables each table declared references by a key whose delete or
  /// update changes its own rows, `CASCADE`, `SET NULL` or `SET DEFAULT`.
  final Map<String, Set<String>> parents = {};

  /// The reaction keys this instance installed and claims.
  List<ReactionKey> claimed = const [];

  /// The keys of [claimed] that only a watcher is told of, whose changes
  /// the delivery deletes as it claims them.
  List<ReactionKey> settled = const [];

  /// The keys of [claimed] a reaction of the project is declared to.
  List<ReactionKey> reacted = const [];

  /// The tables whose capture copies an operation only while they are
  /// followed, which [Reactions.follow] extends.
  Set<String> followable = const {};

  /// The tables whose committed writes wake the delivery ([Reactions.written]):
  /// each table this instance captures, and each table one of them references
  /// by a key that reaches its rows.
  Set<String> wakers = const {};

  /// When this instance last recorded [claimed] in
  /// `__trigger_declared__`, which [Reactions.deliver] does again after
  /// `declarationRefresh`.
  DateTime? declaredAt;

  /// The tables the clients of this instance follow, which [Reactions.follow]
  /// adds to.
  _TableFollows follows = _TableFollows();
}
