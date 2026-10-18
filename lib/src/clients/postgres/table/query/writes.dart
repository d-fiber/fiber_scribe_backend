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

part of 'query.dart';

/// The update and the delete of a query that names its rows.
///
/// Mixed only into [FilteredQuery] and [FilteredSortedQuery], so that a
/// write without a condition or `entireTable()` does not compile. Every
/// write answers a [WriteResult]: a value its column cannot hold, a caller who
/// may write no row, a constraint Postgres refuses and a database out of
/// reach come back as a refusal, never as an exception. A write on a view
/// throws a [StateError].
base mixin _Writes<
  T extends JsonModel,
  W extends Where<W>,
  U extends Updates<U>,
  Q extends QueryBase<T, W, U, Q>
>
    on QueryBase<T, W, U, Q> {
  /// Sets the values [values] writes on the rows of this query, and answers
  /// how many changed.
  ///
  /// ```dart
  /// .update((o) => o.status(OrderStatus.shipped)..shippedAt(Clock.now()))
  /// ```
  ///
  /// Postgres casts each value to the type of its column. The key, the
  /// owner and the columns the database fills have no setter, so an update
  /// cannot move a row out of the caller's reach.
  ///
  /// A value its column cannot hold, a text longer than its `varchar`, is
  /// an `invalid` failure naming the field, before anything is sent.
  ///
  /// Throws an [ArgumentError] when [values] sets no column.
  Future<WriteResult<int>> update(U Function(U o) values) async =>
      _count(_updateStatement(values));

  /// [update], answering the rows as stored.
  ///
  /// ```dart
  /// final shipped = await orderTable
  ///     .where((o) => o.status.eq('paid'))
  ///     .updateReturning((o) => o.status('shipped'));
  /// ```
  Future<WriteResult<List<T>>> updateReturning(U Function(U o) values) async =>
      _returning(_updateStatement(values));

  /// Gives the rows of this query to the account [owner], and answers how
  /// many changed hands; the code a generated `transferTo` calls.
  ///
  /// The rows are those the query reaches to write: the caller's own, or
  /// every row on an unscoped session. The update itself runs past the
  /// owner filter, proved by [system], since the row-level security would
  /// refuse the caller a row that is no longer its own; it is journaled as
  /// a bypass.
  @internal
  Future<WriteResult<int>> transferOwner(System system, Object owner) async {
    _session.refuseView();
    final column = _session.table.owner;
    if (column == null) {
      throw StateError('${_session.table.name} has no owner to transfer.');
    }
    if (_session.reach(write: true) is MatchesNothing) {
      return const Rejected(Refusal.denied('the rows belong to someone else'));
    }
    final statement = SqlStatement()
      ..write('UPDATE ')
      ..writeIdentifier(_session.table.name)
      ..write(' AS ${TableSession.alias} SET');
    _session.writeAssignment(
      statement,
      [column],
      TableSession.encodeJson({column: owner}),
    );
    _writeWhere(statement, write: true);
    final past = _session.table.withoutOwnerFilter(system);
    return WriteFailure.capture(
      _session.table.name,
      () async => (await past.execute(statement)).affectedRows,
    );
  }

  /// The statement of [update], or the refusal of a value its column cannot
  /// hold or of a caller who owns nothing.
  ///
  /// Throws an [ArgumentError] when [values] sets no column.
  WriteResult<SqlStatement> _updateStatement(U Function(U o) values) {
    _session.refuseView();
    final U updates;
    try {
      updates = values(_session.table.updates());
    } on ColumnValueError catch (error) {
      return Rejected(TableSession.refusalOf(error));
    }
    final assignments = updates.values;
    final increments = updates.increments;
    if (assignments.isEmpty && increments.isEmpty) {
      throw ArgumentError('An update sets at least a column.');
    }
    if (_session.reach(write: true) is MatchesNothing) {
      return const Rejected(Refusal.denied('the rows belong to someone else'));
    }
    final statement = SqlStatement()
      ..write('UPDATE ')
      ..writeIdentifier(_session.table.name)
      ..write(' AS ${TableSession.alias} SET');
    _session.writeAssignment(
      statement,
      assignments.keys.toList(growable: false),
      TableSession.encodeJson(assignments),
      increments: increments,
    );
    _writeWhere(statement, write: true);
    return Written(statement);
  }

  /// Deletes the rows of this query, and answers how many were deleted.
  ///
  /// On a table with a `deletedAt` column, the rows are marked deleted, with
  /// the time, and stay in the table: reads leave them out, [restore] gives
  /// them back, and [purge] removes them for good.
  Future<WriteResult<int>> delete() async {
    if (_session.table.schema.deletedAt case final column?) {
      return _mark(column, deleted: true);
    }
    return purge();
  }

  /// Removes the rows of this query from the table for good, and answers
  /// how many, those marked deleted included when it says [withDeleted].
  Future<WriteResult<int>> purge() => _count(_purgeStatement());

  /// [delete], answering the rows as they were, or as marked deleted on a
  /// table with a `deletedAt` column.
  ///
  /// ```dart
  /// final removed = await sessionTable
  ///     .where((o) => o.expiresAt.lt(Clock.now()))
  ///     .deleteReturning();
  /// ```
  Future<WriteResult<List<T>>> deleteReturning() async {
    final column = _session.table.schema.deletedAt;
    final statement = column == null
        ? _purgeStatement()
        : _markStatement(column, deleted: true);
    return _returning(statement);
  }

  /// The rows [statement] writes, read back as stored, or its refusal.
  Future<WriteResult<List<T>>> _returning(
    WriteResult<SqlStatement> statement,
  ) => statement.then(
    (statement) => WriteFailure.capture(
      _session.table.name,
      () async => [
        for (final row in await _session.execute(
          statement..write(' RETURNING ${_session.rowExpression()} AS row'),
        ))
          _session.read(row),
      ],
    ),
  );

  /// How many rows [statement] writes, or its refusal.
  Future<WriteResult<int>> _count(WriteResult<SqlStatement> statement) async =>
      statement.then(
        (statement) => WriteFailure.capture(
          _session.table.name,
          () async => (await _session.execute(statement)).affectedRows,
        ),
      );

  /// The statement of [purge], or the refusal of a caller who may write
  /// none of the rows.
  WriteResult<SqlStatement> _purgeStatement() {
    _session.refuseView();
    if (_session.reach(write: true) is MatchesNothing) {
      return const Rejected(Refusal.denied('the rows belong to someone else'));
    }
    final statement = SqlStatement()
      ..write('DELETE FROM ')
      ..writeIdentifier(_session.table.name)
      ..write(' AS ${TableSession.alias}');
    _writeWhere(statement, write: true);
    return Written(statement);
  }

  /// Gives back the rows of this query that were marked deleted, and
  /// answers how many; nothing on a table without a `deletedAt` column.
  Future<WriteResult<int>> restore() async {
    final column = _session.table.schema.deletedAt;
    if (column == null) return const Written(0);
    return _mark(column, deleted: false);
  }

  /// Sets the deletion mark [column] of the rows of this query, to now when
  /// [deleted], to null otherwise, and answers how many rows it set.
  Future<WriteResult<int>> _mark(String column, {required bool deleted}) =>
      _count(_markStatement(column, deleted: deleted));

  /// The statement of [_mark], or the refusal of a caller who may write
  /// none of the rows.
  WriteResult<SqlStatement> _markStatement(
    String column, {
    required bool deleted,
  }) {
    _session.refuseView();
    if (_session.reach(write: true) is MatchesNothing) {
      return const Rejected(Refusal.denied('the rows belong to someone else'));
    }
    final statement = SqlStatement()
      ..write('UPDATE ')
      ..writeIdentifier(_session.table.name)
      ..write(' AS ${TableSession.alias} SET ')
      ..writeIdentifier(column)
      ..write(deleted ? ' = now()' : ' = NULL');
    _writeWhere(
      statement,
      also: deleted ? null : NullCheck(column, isNull: false),
      withDeleted: !deleted,
      write: true,
    );
    return Written(statement);
  }
}
