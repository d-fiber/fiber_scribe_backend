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

import 'package:engine/services.dart';
import 'package:meta/meta.dart';
import 'package:scribe/src/clients/postgres/connection/database_session.dart';
import 'package:scribe/src/clients/postgres/connection/local_settings.dart';

/// A transaction in progress, or a transaction opened inside one, carried by
/// the zone `Postgres.transaction` runs its body in.
///
/// Every query of the body, on a table or through `Postgres.unscopedSql`,
/// finds it here, so a call inside the body cannot run outside the
/// transaction by mistake.
///
/// The transaction drives `BEGIN`, `COMMIT` and its savepoints itself on a
/// connection the pool lends it, so that what carries no value travels with
/// what follows. `BEGIN` waits
/// for the first statement and leaves with its settings and its savepoint,
/// in one exchange of the simple protocol; the release of a savepoint waits
/// for the next exchange, or for `COMMIT`, which releases it anyway. A
/// transaction whose body sent nothing sends nothing.
///
/// Inside one, [nested] runs a body under a savepoint, rolled back to on its
/// own when the body throws, and [guarded] runs a write under one, so that
/// a constraint that refuses it undoes the write alone and leaves the
/// transaction usable. A body that fails, whatever it throws, is rolled back
/// and its connection goes back to the pool: only a connection whose state
/// is not known is closed.
///
/// `Postgres.transaction` opens one, and each statement of its body goes
/// through [statement]:
///
/// ```dart
/// await ZoneTransaction.open(pool, () async {
///   await ZoneTransaction.current!.statement(
///     scope.settings,
///     (session) => session.execute(sql, parameters: parameters),
///   );
/// });
/// ```
@internal
final class ZoneTransaction {
  /// The transaction of [_line] at [_depth], 0 for the outermost.
  ZoneTransaction._(this._line, this._depth);

  /// The key of the zone value that holds the transaction; private, so no
  /// other code can set or replace it.
  static final Object _key = Object();

  /// The key of the zone value that says which errors refuse a guarded
  /// write, set by [guarded].
  static final Object _guardKey = Object();

  /// The connection and its state, shared with the transactions nested
  /// inside this one.
  final _Line _line;

  /// How deep this transaction is nested, 0 for the outermost; it names
  /// its savepoint.
  final int _depth;

  /// Whether the body of this transaction is still running; a statement
  /// throws once it is false.
  bool _open = true;

  /// Whether the transaction runs `SERIALIZABLE`.
  bool get serializable => _line.serializable;

  /// The transaction of the current zone, or null outside any.
  static ZoneTransaction? get current => Zone.current[_key] as ZoneTransaction?;

  /// Runs [body] in a transaction on a connection of [pool], with
  /// [settings] set for it, `SERIALIZABLE` when [serializable], and answers
  /// what [body] answers.
  ///
  /// The transaction commits when [body] returns and rolls back when it
  /// throws, then the connection goes back to the pool and the error is
  /// thrown again: a failed body keeps the connection, unless a failure left
  /// it in a state that is not known. A body that returns although a
  /// statement of its transaction failed outside a guarded write rolls back
  /// too, and throws the error of that statement.
  static Future<T> open<T>(
    DatabasePool pool,
    Future<T> Function() body, {
    List<(String, String)> settings = const [],
    bool serializable = false,
  }) async {
    late T value;
    var committed = const <void Function()>{};
    final lease = await pool.lease();
    final line = _Line(lease, settings, serializable: serializable);
    final transaction = ZoneTransaction._(line, 0);
    line.top = transaction;
    (Object, StackTrace)? failure;
    try {
      value = await runZoned(
        body,
        zoneValues: {_key: transaction, _guardKey: null},
      );
    } on Object catch (error, stackTrace) {
      failure = (error, stackTrace);
    }
    transaction._open = false;
    try {
      await line.end(commit: failure == null);
    } on Object catch (error, stackTrace) {
      failure ??= (error, stackTrace);
    }
    if (failure == null) committed = line.committed;
    await lease.release(discard: line.discarded);
    if (failure case (final error, final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    for (final callback in committed) {
      callback();
    }
    return value;
  }

  /// Runs [run], a single statement, in a transaction of its own on a
  /// connection of [pool], with [settings] set for it, in one round trip,
  /// and answers what [run] answers.
  ///
  /// A statement on a table under row-level security needs its settings
  /// in a transaction, and [open] would send its `BEGIN` and the settings
  /// with the statement, then wait for its answer to send `COMMIT`: two
  /// round trips. Here `BEGIN` and the settings leave just before the
  /// statement and `COMMIT` just after it, without waiting
  /// ([PostgresLease.execute]). A statement that fails ends its
  /// transaction as `COMMIT` turns into `ROLLBACK`, so the connection goes
  /// back to the pool out of any transaction; one whose state is not
  /// known, a lost socket or a timeout, is closed.
  ///
  /// Answers null, sending nothing, when a value of [settings] holds a
  /// character [setLocalSql] does not write into the text, so that the
  /// caller goes through [open].
  ///
  /// ```dart
  /// await ZoneTransaction.once(pool, scope.settings, (session) => session.execute(sql));
  /// ```
  static Future<R>? once<R>(
    DatabasePool pool,
    List<(String, String)> settings,
    Future<R> Function(DatabaseSession session) run,
  ) {
    if (settings.isEmpty) return null;
    final literal = setLocalSql(settings);
    if (literal == null) return null;
    return _once(pool, literal, run);
  }

  /// Runs [run] as [once] says, with [literal] the `SELECT` of its
  /// settings.
  static Future<R> _once<R>(
    DatabasePool pool,
    String literal,
    Future<R> Function(DatabaseSession session) run,
  ) async {
    final lease = await pool.lease();
    var discard = false;
    try {
      return await run(
        _LeaseSession(lease, before: 'BEGIN; $literal', after: 'COMMIT'),
      );
    } on PostgresServerError {
      rethrow;
    } on Object {
      discard = true;
      rethrow;
    } finally {
      await lease.release(discard: discard);
    }
  }

  /// Runs [callback] once the outermost transaction this one belongs to
  /// has committed, and never when it rolls back; a [callback] registered
  /// twice runs once.
  ///
  /// What a transaction wrote is invisible to every other connection until
  /// its `COMMIT`, so code that tells another part of the server to read
  /// it, such as the delivery of the reactions, waits for this moment. The
  /// callbacks run in the order they were registered, after the connection
  /// went back to the pool and before `Postgres.transaction` returns. A
  /// nested transaction rolled back to its savepoint keeps the callbacks it
  /// registered, so a [callback] tells to look, not that something is
  /// there. It must not throw: the transaction has committed by then, and
  /// its caller would receive an error for a write that succeeded.
  ///
  /// ```dart
  /// ZoneTransaction.current?.whenCommitted(Reactions.wake);
  /// ```
  void whenCommitted(void Function() callback) => _line.committed.add(callback);

  /// Runs [write], a write on a table, so that inside a transaction each of
  /// its statements runs under a savepoint, rolled back to when Postgres
  /// refuses it with an error [refuses] says the caller is answered.
  ///
  /// Postgres aborts the whole transaction at the first error of a
  /// statement, and refuses every statement after until it ends: a write
  /// answered as refused, a duplicate address that answers `409`, would
  /// leave the transaction unable to go on and to commit. Under its
  /// savepoint, only the refused write is undone. An error [refuses] says
  /// no to, a bug or a serialization failure, aborts the transaction as it
  /// would without a savepoint. Outside a transaction, the statement is a
  /// transaction of its own and needs none.
  ///
  /// The savepoint leaves with the settings of the statement, in the same
  /// exchange, and its release with the next exchange: a write that
  /// succeeds costs no round trip more.
  static Future<R> guarded<R>(
    Future<R> Function() write, {
    required bool Function(PostgresServerError error) refuses,
  }) => runZoned(write, zoneValues: {_guardKey: refuses});

  /// Runs [run] on the connection once [settings] are in force, after the
  /// statement before it ends, and answers what [run] answers; null
  /// [settings] leave those in force, for a statement that reads none.
  ///
  /// Two statements of the body started at once, under `Future.wait`, would
  /// otherwise each send their settings and then their statement, and the
  /// driver would run them in that order: the first statement would read the
  /// settings of the second, past the row-level security of its own caller.
  /// Here each statement waits for the one before to end, so its settings
  /// and its text reach Postgres one after the other. A statement whose
  /// settings are those already in force sends none, which saves a round
  /// trip on every statement after the first of a scope.
  ///
  /// [trusted] says whether [run] leaves the settings as they were: raw SQL
  /// may set them itself, so after it the next statement sets its own
  /// again.
  ///
  /// Throws a [StateError] once this transaction has ended, or while a
  /// transaction nested in it runs: a statement left running after its
  /// transaction would fail on a connection back in the pool, or run
  /// outside without anyone knowing, and one run beside a nested
  /// transaction would be rolled back with its savepoint.
  Future<R> statement<R>(
    List<(String, String)>? settings,
    Future<R> Function(DatabaseSession session) run, {
    bool trusted = true,
  }) {
    final refuses =
        Zone.current[_guardKey] as bool Function(PostgresServerError)?;
    return _line.turn(() {
      _checkTurn();
      return _line.statement(settings, run, refuses: refuses, trusted: trusted);
    });
  }

  /// Runs [body] in a transaction nested in this one, under a savepoint,
  /// and answers what [body] answers.
  ///
  /// When [body] throws, or a statement of it failed outside a guarded
  /// write, the transaction rolls back to the savepoint, which undoes what
  /// [body] wrote and nothing before it, and the error is thrown again;
  /// otherwise what [body] wrote commits or rolls back with this one. A
  /// nested body that sends nothing sends no savepoint.
  ///
  /// Throws a [StateError] when a statement of this transaction runs while
  /// [body] does, or another nested one is opened beside it: the savepoint
  /// would take it along.
  Future<T> nested<T>(Future<T> Function() body) async {
    final name = 'scribe_t${_depth + 1}';
    final child = ZoneTransaction._(_line, _depth + 1);
    var healthy = true;
    final savepoint = await _line.turn(() {
      _checkTurn();
      healthy = _line.aborted == null;
      _line.top = child;
      return _line.open(name);
    });
    late T value;
    (Object, StackTrace)? failure;
    try {
      value = await runZoned(body, zoneValues: {_key: child, _guardKey: null});
    } on Object catch (error, stackTrace) {
      failure = (error, stackTrace);
    }
    child._open = false;
    await _line.turn(() async {
      _line.top = this;
      final aborted = _line.aborted;
      if (failure == null && healthy && aborted != null) {
        failure = (aborted, StackTrace.current);
      }
      await _line.close(savepoint, name, rollback: failure != null);
    });
    if (failure case (final error, final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    return value;
  }

  /// A session whose statements run in this transaction through
  /// [statement], without settings and untrusted.
  ///
  /// Throws a [StateError] from a statement once the transaction has ended.
  DatabaseSession get session => _FrameSession(this);

  /// Throws a [StateError] when this transaction has ended, or when a
  /// transaction nested in it runs.
  void _checkTurn() {
    if (!_open) {
      throw StateError(
        'A query ran after the transaction it was started in had ended. '
        'Await it inside Postgres.transaction, or start it outside.',
      );
    }
    if (!identical(_line.top, this)) {
      throw StateError(
        'A query ran while a transaction nested in its own did: await the '
        'nested Postgres.transaction before anything else of the outer one.',
      );
    }
  }
}

/// The connection of a transaction and what it knows of its state.
///
/// The outermost transaction and those nested in it share one, which keeps
/// the order of their statements, the text not sent yet, the settings in
/// force and the error that aborted the transaction.
final class _Line {
  /// The line of a transaction on [connection], the connection a pool lent,
  /// with [settings] set at its start, `SERIALIZABLE` when [serializable].
  _Line(
    this.connection,
    List<(String, String)> settings, {
    required this.serializable,
  }) {
    _pending.add(
      _Step(serializable ? 'BEGIN ISOLATION LEVEL SERIALIZABLE' : 'BEGIN'),
    );
    if (settings.isEmpty) return;
    final literal = setLocalSql(settings);
    if (literal == null) {
      _startSettings = settings;
    } else {
      _pending.add(_Step(literal));
    }
  }

  /// The name of the savepoint of a guarded write.
  static const String _write = 'scribe_write';

  /// The connection the transaction holds until it ends.
  final PostgresLease connection;

  /// Whether the transaction runs `SERIALIZABLE`.
  final bool serializable;

  /// The innermost transaction open on this line, the only one whose
  /// statements may run.
  late ZoneTransaction top;

  /// What runs once the transaction commits, which
  /// [ZoneTransaction.whenCommitted] adds to.
  final Set<void Function()> committed = {};

  /// The statements without values that leave with the next exchange, in
  /// order: `BEGIN`, settings, savepoints and their releases.
  final List<_Step> _pending = [];

  /// The settings of the start of the transaction that hold a value
  /// [setLocalSql] does not write, set with parameters after `BEGIN`.
  List<(String, String)>? _startSettings;

  /// Whether something was sent, after which the transaction must end with
  /// `COMMIT` or `ROLLBACK`.
  bool _begun = false;

  /// The end of the last step [turn] started, which the next one waits for.
  Future<void> _last = Future<void>.value();

  /// The settings the last statement set, or null when none did, raw SQL
  /// ran since, or a savepoint was rolled back to.
  List<(String, String)>? _settings;

  /// The error that aborted the transaction, after which Postgres refuses
  /// every statement until it ends; null while it is healthy.
  Object? aborted;

  /// Whether an error left the connection in a state that is not known,
  /// a lost socket or a timeout, so that it is closed rather than pooled.
  bool _broken = false;

  /// Whether the connection is closed rather than given back to the pool
  /// once the transaction ends: its state is not known, or its `ROLLBACK`
  /// failed.
  bool discarded = false;

  /// Runs [step] once the step before ends, and answers what it answers.
  Future<R> turn<R>(FutureOr<R> Function() step) {
    final previous = _last;
    final done = Completer<void>();
    _last = done.future;
    return previous.then((_) async {
      try {
        return await step();
      } finally {
        done.complete();
      }
    });
  }

  /// Runs [run] after the settings it needs and the savepoint of a guarded
  /// write, as [ZoneTransaction.statement] says.
  ///
  /// [refuses] is the test of a guarded write, null for any other
  /// statement.
  Future<R> statement<R>(
    List<(String, String)>? settings,
    Future<R> Function(DatabaseSession session) run, {
    required bool Function(PostgresServerError error)? refuses,
    required bool trusted,
  }) async {
    if (_startSettings case final start?) {
      _startSettings = null;
      await _flush();
      await _marked(() => setLocal(_LeaseSession(connection), start));
    }
    List<(String, String)>? applied;
    if (settings != null && settings.isNotEmpty && !_holds(settings)) {
      _settings = null;
      final literal = setLocalSql(settings);
      if (literal == null) {
        await _flush();
        await _marked(() => setLocal(_LeaseSession(connection), settings));
        _settings = settings;
      } else {
        _pending.add(_Step(literal));
        applied = settings;
      }
    }
    if (refuses != null) _pending.add(_Step('SAVEPOINT $_write'));
    final steps = List.of(_pending);
    _pending.clear();
    if (steps.isNotEmpty) _begun = true;
    final session = _LeaseSession(
      connection,
      before: steps.isEmpty ? null : steps.map((step) => step.sql).join('; '),
    );
    try {
      final result = await run(session);
      _sent(steps);
      if (applied != null) _settings = applied;
      if (refuses != null) {
        _pending.add(_Step('RELEASE SAVEPOINT $_write'));
      }
      return result;
    } on PostgresServerError catch (error) {
      _sent(steps);
      if (refuses != null && refuses(error)) {
        await _quietly(
          'ROLLBACK TO SAVEPOINT $_write; RELEASE SAVEPOINT $_write',
        );
      } else {
        aborted ??= error;
      }
      rethrow;
    } on Object catch (error) {
      aborted ??= error;
      _broken = true;
      rethrow;
    } finally {
      if (!trusted) _settings = null;
    }
  }

  /// Adds the savepoint [name] to the next exchange, and answers its step.
  _Step open(String name) {
    final step = _Step('SAVEPOINT $name');
    _pending.add(step);
    return step;
  }

  /// Ends the nested transaction whose savepoint [name] is [savepoint],
  /// rolling back to it when [rollback], releasing it otherwise.
  ///
  /// A savepoint never sent is taken out of the next exchange with what
  /// followed it; one that was sent is rolled back to at once, or released
  /// with the next exchange. Releasing it releases the savepoints of the
  /// writes after it, and rolling back to it removes them, so neither stays
  /// waiting.
  Future<void> close(
    _Step savepoint,
    String name, {
    required bool rollback,
  }) async {
    if (!savepoint.sent) {
      final index = _pending.indexOf(savepoint);
      if (index >= 0) _pending.removeRange(index, _pending.length);
      return;
    }
    _pending.clear();
    if (!rollback) {
      _pending.add(_Step('RELEASE SAVEPOINT $name'));
      return;
    }
    _settings = null;
    if (await _quietly(
      'ROLLBACK TO SAVEPOINT $name; RELEASE SAVEPOINT $name',
    )) {
      aborted = null;
    }
  }

  /// Ends the transaction, with `COMMIT` when [commit] and nothing aborted
  /// it, with `ROLLBACK` otherwise, after every statement started before.
  ///
  /// Throws the error that aborted the transaction when [commit] although
  /// one did. A connection in a state that is not known, or whose
  /// `ROLLBACK` failed, is closed, so that the pool opens another.
  Future<void> end({required bool commit}) => turn(() async {
    if (!_begun) return;
    if (_broken) {
      discarded = true;
      if (commit) Error.throwWithStackTrace(aborted!, StackTrace.current);
      return;
    }
    final error = aborted;
    if (commit && error == null) {
      try {
        await connection.execute('COMMIT', simple: true);
      } on PostgresServerError {
        rethrow;
      } on Object {
        discarded = true;
        rethrow;
      }
      return;
    }
    try {
      await connection.execute('ROLLBACK', simple: true);
    } on Object {
      discarded = true;
      rethrow;
    }
    if (commit) Error.throwWithStackTrace(error!, StackTrace.current);
  });

  /// Marks [steps] sent, once Postgres answered the statement they left
  /// with.
  ///
  /// They left before the statement in the same round trip, so an answer
  /// of Postgres, an error included, says they reached it: a savepoint
  /// among them is rolled back to or released, never taken out of the next
  /// exchange.
  void _sent(List<_Step> steps) {
    for (final step in steps) {
      step.sent = true;
    }
  }

  /// Sends the statements of [_pending] in one exchange, and marks them
  /// sent once Postgres ran them; does nothing when there is none.
  Future<void> _flush() async {
    if (_pending.isEmpty) return;
    final steps = List.of(_pending);
    _pending.clear();
    _begun = true;
    await _send(steps.map((step) => step.sql).join('; '));
    for (final step in steps) {
      step.sent = true;
    }
  }

  /// Sends [sql], statements without values, in one exchange of the
  /// simple protocol.
  Future<void> _send(String sql) => _marked(
    () => connection.execute(sql, simple: true),
  );

  /// Sends [sql] as [_send] does, and answers whether Postgres ran it,
  /// keeping its error as the one that aborted the transaction instead of
  /// throwing it, for a rollback to a savepoint while another error is on
  /// its way.
  Future<bool> _quietly(String sql) async {
    try {
      await _send(sql);
      return true;
    } on Object {
      return false;
    }
  }

  /// Runs [action], a statement of this line, and keeps its error as the
  /// one that aborted the transaction before throwing it again.
  Future<R> _marked<R>(Future<R> Function() action) async {
    try {
      return await action();
    } on PostgresServerError catch (error) {
      aborted ??= error;
      rethrow;
    } on Object catch (error) {
      aborted ??= error;
      _broken = true;
      rethrow;
    }
  }

  /// Whether [settings] are those the last statement set, value for value.
  bool _holds(List<(String, String)> settings) {
    final current = _settings;
    if (current == null || current.length != settings.length) return false;
    for (var index = 0; index < settings.length; index++) {
      if (current[index] != settings[index]) return false;
    }
    return true;
  }
}

/// A statement without values waiting for the next exchange of a [_Line].
final class _Step {
  /// The step that sends [sql].
  _Step(this.sql);

  /// The text sent, such as `SAVEPOINT scribe_t1`.
  final String sql;

  /// Whether Postgres ran it, which a nested transaction reads to know
  /// whether its savepoint exists.
  bool sent = false;
}

/// The session [ZoneTransaction.session] answers, whose statements run
/// through [ZoneTransaction.statement].
final class _FrameSession implements DatabaseSession {
  /// The session of [_transaction].
  _FrameSession(this._transaction);

  /// The transaction the statements run in.
  final ZoneTransaction _transaction;

  @override
  Future<PostgresAnswer> execute(
    String sql, {
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool simple = false,
    bool describe = false,
    Duration? timeout,
  }) => _transaction.statement(
    null,
    (session) => session.execute(
      sql,
      parameters: parameters,
      types: types,
      simple: simple,
      describe: describe,
      timeout: timeout,
    ),
    trusted: false,
  );
}

/// The connection a transaction holds, seen as a session.
///
/// The statements without values that wait for the next exchange, the
/// `BEGIN`, the settings and the savepoints of the transaction, leave with
/// its first statement in the same round trip ([PostgresLease.execute]),
/// rather than in one round trip of their own before it.
final class _LeaseSession implements DatabaseSession {
  /// The session of [_lease], whose first statement sends [before] just
  /// before it and [after] just after it.
  _LeaseSession(this._lease, {String? before, String? after})
    : _before = before,
      _after = after;

  /// The connection lent to the transaction.
  final PostgresLease _lease;

  /// The statements sent just before the next statement, none once sent.
  String? _before;

  /// The statements sent just after the next statement, none once sent.
  String? _after;

  @override
  Future<PostgresAnswer> execute(
    String sql, {
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool simple = false,
    bool describe = false,
    Duration? timeout,
  }) {
    final (before, after) = (_before, _after);
    _before = _after = null;
    return _lease.execute(
      sql,
      parameters: parameters,
      types: types,
      simple: simple,
      describe: describe,
      before: before,
      after: after,
      timeout: timeout,
    );
  }
}
