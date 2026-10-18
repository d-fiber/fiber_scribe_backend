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

import 'package:postgres/postgres.dart' as pg;
import 'package:scribe/src/clients/postgres/connection/target_session.dart';

/// A pool of connections to the first of several hosts that answers with
/// the kind of session its address asks for.
///
/// The pool of the driver spreads its connections over its hosts in turn,
/// and a connection that cannot open fails the query that asked for it.
/// Behind an address of a primary and its standby, that sends one write in
/// two to a server that refuses writes, and keeps failing on a host that is
/// down. This pool sends every new connection to one host, the current one,
/// and moves to the next host in the order of the address when a
/// connection to it cannot open or opens on the wrong kind of session, so a
/// promoted standby takes over without a restart.
///
/// A connection is tried again on another host only while nothing has run
/// on it: a failure once a statement was sent is the caller's, since the
/// statement may have taken effect. A pool full of busy connections is not
/// a host failure either, and its timeout is thrown as it is. The current
/// host stays current until it fails, rather than going back to the first
/// host for each connection as libpq does: a host that is down would
/// otherwise cost every new connection a full connection timeout.
///
/// `DatabasePools` opens one per address:
///
/// ```dart
/// final pool = FailoverPool(address.endpoints, address.target, address.settings);
/// await pool.execute('SELECT 1');
/// ```
final class FailoverPool implements pg.Pool<void> {
  /// A pool on [endpoints], in the order they are tried, whose sessions
  /// are of the kind [target], opened with [settings].
  FailoverPool(
    List<pg.Endpoint> endpoints,
    TargetSession target,
    pg.PoolSettings settings,
  ) : _target = target,
      _selections = [
        for (final endpoint in endpoints)
          pg.EndpointSelection(endpoint: endpoint),
      ],
      _open = settings.onOpen {
    _pool = pg.Pool<_Attempt>.withSelector(_select, settings: settings);
  }

  /// The query that tells the kind of a session: whether its server is in
  /// recovery, and whether its transactions refuse writes.
  static const String _sessionQuery =
      "SELECT pg_is_in_recovery(), current_setting('transaction_read_only')";

  /// One selection per host, in the order of the address.
  final List<pg.EndpointSelection> _selections;

  /// The kind of session each new connection must have.
  final TargetSession _target;

  /// What each new connection runs once open, from the settings of the
  /// address, after its session is checked.
  final Future<void> Function(pg.Connection connection)? _open;

  /// The pool of the driver, which opens and keeps the connections.
  late final pg.Pool<_Attempt> _pool;

  /// The index of the host new connections go to.
  int _current = 0;

  @override
  bool get isOpen => _pool.isOpen;

  @override
  Future<void> get closed => _pool.closed;

  @override
  Future<void> close({bool force = false}) => _pool.close(force: force);

  @override
  Future<pg.Result> execute(
    Object query, {
    Object? parameters,
    bool ignoreRows = false,
    pg.QueryMode? queryMode,
    Duration? timeout,
  }) => withConnection(
    (connection) => connection.execute(
      query,
      parameters: parameters,
      ignoreRows: ignoreRows,
      queryMode: queryMode,
      timeout: timeout,
    ),
  );

  /// Prepares [query] on a connection of the current host, which stays
  /// reserved until the statement is disposed.
  ///
  /// A connection that cannot open here is not tried on another host.
  @override
  Future<pg.Statement> prepare(Object query) => _pool.prepare(query);

  @override
  Future<R> run<R>(
    Future<R> Function(pg.Session session) fn, {
    pg.SessionSettings? settings,
    void locality,
  }) => withConnection(
    (connection) => connection.run(fn, settings: settings),
  );

  @override
  Future<R> runTx<R>(
    Future<R> Function(pg.TxSession session) fn, {
    pg.TransactionSettings? settings,
    void locality,
  }) => withConnection(
    (connection) => connection.runTx(fn, settings: settings),
  );

  /// Runs [fn] on a connection of the first host, from the current one,
  /// that opens with the kind of session this pool asks for.
  ///
  /// Each host is tried once; [TargetSession.preferStandby] then tries
  /// them all again for any session. When none opens, the error of the
  /// last host is thrown.
  ///
  /// Throws an [UnsupportedError] when given [settings]: a connection of
  /// this pool takes those of its address only.
  @override
  Future<R> withConnection<R>(
    Future<R> Function(pg.Connection connection) fn, {
    pg.ConnectionSettings? settings,
    void locality,
  }) async {
    if (settings != null) {
      throw UnsupportedError('a connection takes the settings of its address');
    }
    try {
      try {
        return await _onSomeHost(fn, _target);
      } on _NoHost {
        if (_target != TargetSession.preferStandby) rethrow;
        return await _onSomeHost(fn, TargetSession.any);
      }
    } on _NoHost catch (none) {
      Error.throwWithStackTrace(none.error, none.stackTrace);
    }
  }

  /// Runs [fn] on the first host, from the current one, whose new
  /// connections open with a session of the kind [target], and makes it
  /// current.
  ///
  /// Throws a [_NoHost] with the error of the last host when no host
  /// opens such a connection.
  Future<R> _onSomeHost<R>(
    Future<R> Function(pg.Connection connection) fn,
    TargetSession target,
  ) async {
    final first = _current;
    final hosts = _selections.length;
    for (var tried = 0; ; tried++) {
      final attempt = _Attempt((first + tried) % hosts);
      try {
        final result = await _pool.withConnection(
          (connection) {
            attempt.started = true;
            return fn(connection);
          },
          settings: _checking(target),
          locality: attempt,
        );
        _current = attempt.host;
        return result;
      } on Object catch (error, stackTrace) {
        if (!attempt.selected || attempt.started) rethrow;
        if (_current == attempt.host) _current = (attempt.host + 1) % hosts;
        if (tried + 1 == hosts) throw _NoHost(error, stackTrace);
      }
    }
  }

  /// The host [context] asks for, marking its attempt as past the wait for
  /// a free connection.
  pg.EndpointSelection _select(pg.EndpointSelectorContext<_Attempt> context) {
    final attempt = context.locality!..selected = true;
    return _selections[attempt.host];
  }

  /// The settings that check a new connection has a session of the kind
  /// [target], then run what the address runs on it; none when [target] is
  /// [TargetSession.any], which checks nothing.
  pg.ConnectionSettings? _checking(TargetSession target) {
    if (target == TargetSession.any) return null;
    return pg.ConnectionSettings(
      onOpen: (connection) async {
        final row = (await connection.execute(_sessionQuery)).single;
        if (!target.accepts(
          inRecovery: row[0]! as bool,
          readOnly: row[1] == 'on',
        )) {
          throw pg.PgException(
            'The session is not ${target.name}, as target_session_attrs '
            'asks.',
          );
        }
        await _open?.call(connection);
      },
    );
  }
}

/// One try of a connection on one host, which the selector of the pool
/// reads and marks.
final class _Attempt {
  /// A try on the host at [host] in the order of the address.
  _Attempt(this.host);

  /// The index of the host this try goes to.
  final int host;

  /// Whether the pool asked for the host, which it does once a connection
  /// is free: a failure before is the pool's wait, not the host's.
  bool selected = false;

  /// Whether the caller's work began on the connection, after which a
  /// failure is never tried again.
  bool started = false;
}

/// The failure of every host of a pool to open a connection, carrying the
/// error of the last one.
final class _NoHost implements Exception {
  /// The failure whose last host failed with [error] at [stackTrace].
  _NoHost(this.error, this.stackTrace);

  /// The error of the last host tried.
  final Object error;

  /// Where [error] was thrown.
  final StackTrace stackTrace;
}
