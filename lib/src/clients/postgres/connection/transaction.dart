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
import 'database_session.dart';
import 'lease_session.dart';
import 'local_settings.dart';
import 'transaction_line.dart';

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
  final TransactionLine _line;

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
    final line = TransactionLine(lease, settings, serializable: serializable);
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
        LeaseSession(lease, before: 'BEGIN; $literal', after: 'COMMIT'),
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
    final refuses = Zone.current[_guardKey] as bool Function(PostgresServerError)?;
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
