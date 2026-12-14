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

/// The state a transaction shares with those nested in it.
///
/// `ZoneTransaction` reads only what this library makes public; the
/// statements that wait, the settings in force and the state of the
/// connection stay private here.
library;

import 'dart:async';

import 'package:engine/services.dart';
import 'package:meta/meta.dart';

import 'database_session.dart';
import 'lease_session.dart';
import 'local_settings.dart';

/// The connection of a transaction and what it knows of its state.
///
/// The outermost transaction and those nested in it share one, which keeps
/// the order of their statements, the text not sent yet, the settings in
/// force and the error that aborted the transaction.
@internal
final class TransactionLine {
  /// The line of a transaction on [connection], the connection a pool lent,
  /// with [settings] set at its start, `SERIALIZABLE` when [serializable].
  TransactionLine(
    this.connection,
    List<(String, String)> settings, {
    required this.serializable,
  }) {
    _pending.add(
      TransactionStep(serializable ? 'BEGIN ISOLATION LEVEL SERIALIZABLE' : 'BEGIN'),
    );
    if (settings.isEmpty) return;
    final literal = setLocalSql(settings);
    if (literal == null) {
      _startSettings = settings;
    } else {
      _pending.add(TransactionStep(literal));
    }
  }

  /// The name of the savepoint of a guarded write.
  static const String _write = 'scribe_write';

  /// The connection the transaction holds until it ends.
  final PostgresLease connection;

  /// Whether the transaction runs `SERIALIZABLE`.
  final bool serializable;

  /// The innermost transaction open on this line, the only one whose
  /// statements may run, a `ZoneTransaction` compared by identity.
  late Object top;

  /// What runs once the transaction commits, which
  /// `ZoneTransaction.whenCommitted` adds to.
  final Set<void Function()> committed = {};

  /// The statements without values that leave with the next exchange, in
  /// order: `BEGIN`, settings, savepoints and their releases.
  final List<TransactionStep> _pending = [];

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
  /// write, as `ZoneTransaction.statement` says.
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
      await _marked(() => setLocal(LeaseSession(connection), start));
    }
    List<(String, String)>? applied;
    if (settings != null && settings.isNotEmpty && !_holds(settings)) {
      _settings = null;
      final literal = setLocalSql(settings);
      if (literal == null) {
        await _flush();
        await _marked(() => setLocal(LeaseSession(connection), settings));
        _settings = settings;
      } else {
        _pending.add(TransactionStep(literal));
        applied = settings;
      }
    }
    if (refuses != null) _pending.add(TransactionStep('SAVEPOINT $_write'));
    final steps = List.of(_pending);
    _pending.clear();
    if (steps.isNotEmpty) _begun = true;
    final session = LeaseSession(
      connection,
      before: steps.isEmpty ? null : steps.map((step) => step.sql).join('; '),
    );
    try {
      final result = await run(session);
      _sent(steps);
      if (applied != null) _settings = applied;
      if (refuses != null) {
        _pending.add(TransactionStep('RELEASE SAVEPOINT $_write'));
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
  TransactionStep open(String name) {
    final step = TransactionStep('SAVEPOINT $name');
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
    TransactionStep savepoint,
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
      _pending.add(TransactionStep('RELEASE SAVEPOINT $name'));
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
  void _sent(List<TransactionStep> steps) {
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

/// A statement without values waiting for the next exchange of a [TransactionLine].
@internal
final class TransactionStep {
  /// The step that sends [sql].
  TransactionStep(this.sql);

  /// The text sent, such as `SAVEPOINT scribe_t1`.
  final String sql;

  /// Whether Postgres ran it, which a nested transaction reads to know
  /// whether its savepoint exists.
  bool sent = false;
}
