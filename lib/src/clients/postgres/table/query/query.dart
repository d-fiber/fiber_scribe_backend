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

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:engine/services.dart';
import 'package:meta/meta.dart';
import 'package:scribe/src/clients/postgres/codec/column_limits.dart';
import 'package:scribe/src/clients/postgres/connection/transaction.dart';
import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/errors/sql_state.dart';
import 'package:scribe/src/clients/postgres/errors/unsafe_query_error.dart';
import 'package:scribe/src/clients/postgres/errors/write_failure.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/clients/postgres/sql/sql_statement.dart';
import 'package:scribe/src/clients/postgres/table/condition/condition.dart';
import 'package:scribe/src/clients/postgres/table/field/field.dart';
import 'package:scribe/src/clients/postgres/table/session/table_session.dart';
import 'package:scribe/src/clients/postgres/table/table.dart';
import 'package:scribe/src/clients/postgres/table/updates.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/types/errors/refusal.dart';
import 'package:scribe/src/types/models/json_model.dart';
import 'package:scribe/src/types/pagination/cursor_page.dart';
import 'package:scribe/src/types/pagination/page.dart';
import 'package:scribe/src/types/pagination/page_request.dart';
import 'package:scribe/src/types/scope/system.dart';

part 'grouped_query.dart';
part 'include_shape.dart';
part 'included_query.dart';
part 'keyset_cursor.dart';
part 'link_steps.dart';
part 'pages.dart';
part 'query_state.dart';
part 'related_count.dart';
part 'relation_link.dart';
part 'selection.dart';
part 'selection_source.dart';
part 'steps.dart';
part 'through.dart';
part 'writes.dart';

/// A read or a write on the rows of a table, built step by step, whose
/// type says what it may do yet.
///
/// The two costly mistakes of a query builder are an update or a delete
/// that forgot its condition, which touches every row, and a page read
/// without an order, which overlaps the next page because Postgres gives
/// no order of its own. A check at run time finds them in production;
/// here the method is not there until the step that makes it safe, so the
/// mistake does not compile.
///
/// Four steps share this base, each a type of its own:
///
/// | Step | Obtained by | Adds |
/// | --- | --- | --- |
/// | [Query] | `table.all` | reads |
/// | [FilteredQuery] | `where`, `entireTable` | `update`, `delete`, `purge`, `restore` |
/// | [SortedQuery] | `order` | `page`, `pageAfter`, `distinctOn` |
/// | [FilteredSortedQuery] | `where` and `order` | all of the above |
///
/// Every step reads ([get], [one], [count], [exists], [sum], [select],
/// [inBatches]), locks ([forUpdate], [skipLocked]), groups ([groupBy]) and
/// includes relations ([include]). A query is immutable: each method
/// answers a new one, so a base query can be kept and specialized without
/// the branches interfering, and nothing is sent before a read or a write.
/// The owner filter of the table, and the mark of a soft delete, are added
/// to the `WHERE` when the query runs, never by the caller.
///
/// A query starts from the table, gains its conditions and its order, and
/// ends with a read or a write.
///
/// ```dart
/// final paid = await orderTable
///     .where((o) => o.status.eq('paid')..total.gt(0))
///     .order((o) => o.createdAt, descending: true)
///     .limit(50)
///     .get();
///
/// final shipped = await orderTable
///     .where((o) => o.status.eq('paid'))
///     .update((o) => o.status('shipped'));
///
/// orderTable.all.update(...);               // does not compile
/// orderTable.all.entireTable().delete();    // every row, said aloud
/// ```
@immutable
sealed class QueryBase<
  T extends JsonModel,
  W extends Where<W>,
  U extends Updates<U>,
  Q extends QueryBase<T, W, U, Q>
> {
  /// A query of the step of the subclass on [state], for the constructors
  /// of the four steps.
  const QueryBase._(_QueryState<T, W, U> state) : _state = state;

  /// The most rows [get] reads when no limit is given.
  ///
  /// A read that finds more throws rather than answering a truncated list:
  /// past this size, a list belongs in a page.
  static const int maxRows = 1000;

  /// What this query holds: its session, conditions, order, bounds and
  /// lock, shared by every step.
  final _QueryState<T, W, U> _state;

  /// The session this query runs on, scoped to the caller or unscoped.
  TableSession<T, Object, W, U, Object> get _session => _state.session;

  /// The conditions of this query, null when it reaches every row.
  Condition? get _condition => _state.condition;

  /// The columns this query is sorted by, each with whether it descends.
  List<(String, bool)> get _order => _state.order;

  /// A query of the same step as this one, on [state].
  Q _next(_QueryState<T, W, U> state);

  /// This query, reading at most [count] rows, from 1 to [maxRows].
  ///
  /// With a limit, [get] reads up to [count] rows and never throws for
  /// finding more. Throws an [ArgumentError] for a [count] out of bounds.
  Q limit(int count) =>
      _next(_state.copyWith(limit: _rowCount(count, 'count')));

  /// This query, skipping the first [count] rows.
  ///
  /// Postgres still walks the rows it skips, so a deep offset costs as much
  /// as reading them: past a few pages, `pageAfter` on a sorted query keeps
  /// the same cost. Throws an [ArgumentError] for a negative [count].
  Q offset(int count) {
    if (count < 0) throw ArgumentError.value(count, 'count', 'is negative');
    return _next(_state.copyWith(offset: count));
  }

  /// This query, locking the rows it reads until the transaction ends, so
  /// that another transaction that locks or writes them waits.
  ///
  /// ```dart
  /// await Postgres.transaction(() async {
  ///   final account = await walletTable.where((o) => o.id.eq(id)).forUpdate().one();
  ///   await walletTable.where((o) => o.id.eq(id)).update((o) => o.balance(account!.balance - price));
  /// });
  /// ```
  ///
  /// Read and write between the lock and the end of the transaction see no
  /// change made by another; without it, two requests can both read the
  /// same balance and both spend it. Reading it outside `Postgres.transaction`
  /// throws a [StateError]: the lock would end with its own statement.
  Q forUpdate() => _next(_state.copyWith(lock: RowLock.forUpdate));

  /// This query, locking the rows it reads and passing over those another
  /// transaction holds, for workers that share a table of jobs.
  ///
  /// ```dart
  /// final next = await jobTable.where((o) => o.state.eq('waiting')).order((o) => o.createdAt).limit(10).skipLocked().get();
  /// ```
  ///
  /// Like [forUpdate], it is read inside `Postgres.transaction`.
  Q skipLocked() => _next(_state.copyWith(lock: RowLock.skipLocked));

  /// This query, read from the replica of `DATABASE_READ_URL` when one is
  /// open and the query runs outside a transaction; from the database
  /// otherwise.
  ///
  /// A replica lags behind the database by the time it takes to copy a
  /// write, so a read that must see a write just made never says it. It is
  /// for the heavy reads that can be a moment late: a report, an export, a
  /// count shown on a dashboard.
  Q fromReplica() => _next(_state.copyWith(fromReplica: true));

  /// This query, reaching the rows marked deleted as well, on a table with
  /// a `deletedAt` column; the same query elsewhere.
  ///
  /// ```dart
  /// final archived = await teamTable.all.withDeleted().count();
  /// ```
  Q withDeleted() => _next(_state.copyWith(withDeleted: true));

  /// The rows of this query.
  ///
  /// Without a [limit], at most [maxRows] rows are read, and finding more
  /// throws an [UnsafeQueryError] rather than answering part of the list.
  Future<List<T>> get() async => [
    for (final row in await _rows()) _session.read(row),
  ];

  /// The plan Postgres chooses for the rows of this query, as `EXPLAIN`
  /// writes it, one line per step.
  ///
  /// ```dart
  /// print(await orderTable.where((o) => o.status.eq('paid')).explain());
  /// // Index Scan using orders_status on orders t ...
  /// ```
  ///
  /// The query is planned, not run, under the same owner filter as [get],
  /// so a missing index shows as a `Seq Scan` before it costs anything.
  Future<String> explain() async {
    final plan = await _session.execute(
      _select(
        limit: _state.limit ?? maxRows + 1,
        offset: _state.offset,
        prefix: 'EXPLAIN ',
      ),
    );
    return [for (final row in plan) row[0]! as String].join('\n');
  }

  /// [count] rows of this query taken at random, from 1 to [maxRows].
  ///
  /// ```dart
  /// final picks = await productTable.where((o) => o.inStock.eq(true)).sample(3);
  /// ```
  ///
  /// It sorts every row the query reaches, `ORDER BY random()`, so it suits
  /// a few thousand rows, not a table of millions.
  ///
  /// Throws an [ArgumentError] for a [count] out of bounds.
  Future<List<T>> sample(int count) async {
    _rowCount(count, 'count');
    final statement = SqlStatement()
      ..write('SELECT ${_session.rowExpression()} AS row FROM ')
      ..writeIdentifier(_session.table.name)
      ..write(' AS ${TableSession.alias}');
    _writeWhere(statement);
    statement
      ..write(' ORDER BY random() LIMIT ')
      ..writeParameter(count);
    return [for (final row in await _readRows(statement)) _session.read(row)];
  }

  /// The values [read] takes from each row of this query, or from all of
  /// them at once.
  ///
  /// ```dart
  /// final latest = await orderTable
  ///     .where((o) => o.status.eq(OrderStatus.paid))
  ///     .order((o) => o.createdAt, descending: true)
  ///     .limit(20)
  ///     .select((r) => (id: r.value((o) => o.id), total: r.value((o) => o.totalCents)));
  ///
  /// final totals = await orderTable.all
  ///     .select((r) => (orders: r.count(), revenue: r.sum((o) => o.totalCents)));
  /// ```
  ///
  /// [read] either reads values, one entry per row, under the order and the
  /// limit of this query; or only aggregates, one entry for all the rows.
  /// Mixing both throws a [StateError]: a value per row and a count of all
  /// of them belong in a [groupBy]. The type of each entry is the one
  /// [read] returns, a record or a class.
  Future<List<R>> select<R>(R Function(Selection<W> r) read) =>
      _selectRows(this, read);

  /// This query, gathered into one group per value of the column [column]
  /// names; a second call adds a second column.
  ///
  /// ```dart
  /// final byStatus = await orderTable.all
  ///     .groupBy((o) => o.status)
  ///     .select((g) => (status: g.value((o) => o.status), orders: g.count()));
  /// ```
  ///
  /// An order, a limit or an offset of this query does not apply to the
  /// groups.
  GroupedQuery<T, W, U> groupBy(Field<W, Object?> Function(W o) column) =>
      GroupedQuery._(this, [_GroupKey.of(column(_session.table.columns()))]);

  /// This query, gathered into one group per [unit] of the time the column
  /// [column] names: a day, a month.
  ///
  /// ```dart
  /// final perMonth = await orderTable.all
  ///     .groupByTime((o) => o.createdAt, TimeUnit.month)
  ///     .select((g) => (month: g.time((o) => o.createdAt, TimeUnit.month), orders: g.count()));
  /// ```
  ///
  /// The time is cut in UTC, the time zone of every connection.
  GroupedQuery<T, W, U> groupByTime(
    OrderedField<W, DateTime?> Function(W o) column,
    TimeUnit unit,
  ) => GroupedQuery._(this, [
    _GroupKey.time(_session.table, column(_session.table.columns()), unit),
  ]);

  /// This query, reading with each row what the relation [link] loads for
  /// it: the rows that reference it, or the row it references.
  ///
  /// ```dart
  /// final rows = await orderTable
  ///     .where((o) => o.status.eq(OrderStatus.paid))
  ///     .include((o) => o.orderLines.include((l) => l.product))
  ///     .and((o) => o.notes)
  ///     .get();
  /// final (order, lines, notes) = rows.first;
  /// ```
  ///
  /// The relations are generated from the `Ref` of each model. Each is read
  /// in one more query, under the owner filter of its own table.
  IncludedQuery<T, W, (T, X)> include<X>(
    RelationLink<W, T, X> Function(W o) link,
  ) => IncludedQuery._(this, _With1<T, X>(link(_session.table.columns())));

  /// The rows of this query as Postgres writes them, at most [maxRows]
  /// without a [limit].
  ///
  /// Throws an [UnsafeQueryError] when more match without a limit, rather
  /// than answer part of the list.
  Future<List<PostgresRow>> _rows() async {
    final bounded = _state.limit == null;
    final statement = _select(
      limit: _state.limit ?? maxRows + 1,
      offset: _state.offset,
    );
    final rows = await _readRows(statement);
    if (bounded && rows.length > maxRows) {
      throw UnsafeQueryError.tooManyRows(_session.table.name, maxRows);
    }
    return rows;
  }

  /// The single row of this query, or `null` when there is none.
  ///
  /// Two rows read where one was expected is a mistake in the query, and
  /// throws a [StateError] instead of answering one of them at random.
  Future<T?> one() async {
    final rows = await _readRows(
      _select(limit: 2, offset: _state.offset),
    );
    if (rows.length > 1) {
      throw StateError('More than one row of ${_session.table.name} matched.');
    }
    return rows.isEmpty ? null : _session.read(rows.single);
  }

  /// How many rows match this query.
  ///
  /// Like [exists] and [sum], it reads every row the conditions and the
  /// owner filter let through: an order, a limit and an offset change what
  /// [get] reads, not how many rows match.
  Future<int> count() async {
    final rows = await _readRows(
      _aggregate(const _Aggregate.count().expression),
    );
    return rows.single[0]! as int;
  }

  /// Whether a row matches this query.
  Future<bool> exists() async {
    final rows = await _readRows(
      _aggregate('EXISTS (SELECT 1', close: ')'),
    );
    return rows.single[0]! as bool;
  }

  /// The sum of the column [column] names over the rows of this query, zero
  /// when none matches.
  ///
  /// ```dart
  /// final total = await orderTable.where((o) => o.status.eq(OrderStatus.paid)).sum((o) => o.totalCents);
  /// ```
  ///
  /// Only a column of numbers, an `int` or a `double`, has a sum: a date,
  /// a duration or a text does not compile here. A sum of `bigint` values
  /// past the range of an `int` throws a [FormatException] rather than
  /// answer a wrong number.
  Future<V> sum<V extends num>(
    OrderedField<W, V?> Function(W o) column,
  ) async =>
      _parseNumber<V>(await _sumText(column(_session.table.columns()).name));

  /// The sum of the `numeric` column [column] names over the rows of this
  /// query, exact, zero over no row.
  ///
  /// ```dart
  /// final revenue = await orderTable
  ///     .where((o) => o.paidAt.gte(since))
  ///     .sumDecimal((o) => o.total);
  /// ```
  Future<Decimal> sumDecimal(
    OrderedField<W, Decimal?> Function(W o) column,
  ) async =>
      Decimal.parse(await _sumText(column(_session.table.columns()).name));

  /// The sum of the column [column] over the rows of this query, as the
  /// text Postgres writes, so that no digit is lost.
  Future<String> _sumText(String column) async {
    final rows = await _readRows(
      _aggregate(_Aggregate.sum(column).asText().expression),
    );
    return rows.single[0]! as String;
  }

  /// Every row of this query, in batches of [size] rows, from 1 to
  /// [maxRows], each read by its own statement.
  ///
  /// ```dart
  /// await for (final batch in orderTable.unscoped(system).all.inBatches(500)) {
  ///   await archive(batch);
  /// }
  /// ```
  ///
  /// For an export or a migration of data, past the [maxRows] of [get]:
  /// the rows come in the order of this query, then of the key, and each
  /// batch starts after the last row of the one before, with no offset to
  /// walk and no transaction held open between two batches. A row written
  /// meanwhile is read when it falls after the place reached.
  ///
  /// Throws an [ArgumentError] at once for a [size] out of bounds.
  Stream<List<T>> inBatches([int size = 500]) =>
      _batches(_rowCount(size, 'size'));

  /// The batches of [inBatches], once [size] is checked: each page by
  /// cursor starts after the last row of the one before, until a page says
  /// no more follow.
  Stream<List<T>> _batches(int size) async* {
    String? after;
    do {
      final page = await _keysetPage(
        CursorRequest(size: size, after: after, maxSize: maxRows),
      );
      if (page.items.isNotEmpty) yield page.items;
      after = page.next;
    } while (after != null);
  }

  /// The page [request] asks for by cursor, in the order of this query and
  /// then of the key, which `pageAfter` and [inBatches] read.
  ///
  /// Throws an [ArgumentError] when the order names a column that accepts
  /// null, a [StateError] for a query with a `distinctOn`, and an `invalid`
  /// [Refusal] for a cursor this query did not give, including one that
  /// decodes but holds a value its column cannot read, such as a text where
  /// the order has a number: the client forged it, and Postgres refusing
  /// the value is not a fault of the server.
  Future<CursorPage<T>> _keysetPage(CursorRequest request) async {
    if (_state.distinctOn.isNotEmpty) {
      throw StateError('A cursor cannot place a row after a distinctOn.');
    }
    final table = _session.table;
    final columns = [
      ..._order,
      for (final key in table.keys)
        if (!_order.any((entry) => entry.$1 == key)) (key, false),
    ];
    for (final (name, _) in columns) {
      final column = table.schema.columns.where((c) => c.name == name).first;
      if (!column.notNull) {
        throw ArgumentError.value(
          name,
          'order',
          'accepts null, so a cursor cannot place a row after it',
        );
      }
    }
    final after = request.after;
    final state = _state.copyWith(
      order: columns,
      condition: after == null
          ? null
          : _withCondition(Keyset(columns, _decodeCursor(after, columns))),
    );
    final PostgresAnswer rows;
    try {
      rows = await _readRows(_next(state)._select(limit: request.size + 1));
    } on Refusal catch (refusal) {
      if (after == null || !identical(refusal, unreadableValueRefusal)) {
        rethrow;
      }
      throw _forgedCursor;
    } on PostgresServerError catch (error) {
      if (after == null || !SqlState.of(error).isDataException) {
        rethrow;
      }
      throw _forgedCursor;
    }
    final json = [
      for (final row in rows) row.toColumnMap()['row']! as Map<String, Object?>,
    ];
    final more = json.length > request.size;
    final items = more ? json.sublist(0, request.size) : json;
    return CursorPage(
      List.unmodifiable([for (final row in items) table.read(row)]),
      more ? _encodeCursor(items.last, columns) : null,
    );
  }

  /// The condition of this query and [also].
  Condition _withCondition(Condition also) {
    final current = _condition;
    return current == null ? also : current & also;
  }

  /// Runs [reads], which send more than one statement, in one transaction
  /// when this query reads under row-level security, outside a transaction
  /// and not from the replica; runs it as it is otherwise.
  ///
  /// Each statement on such a table opens a transaction of its own, with
  /// its `BEGIN`, its settings and its `COMMIT`; sharing one saves the
  /// `BEGIN` and the `COMMIT` of each statement after the first. On a table without
  /// row-level security a statement is a single round trip, which a
  /// transaction would make three.
  Future<R> _together<R>(Future<R> Function() reads) {
    final schema = _session.table.schema;
    if ((schema.guarded || schema.view != null) &&
        !_state.fromReplica &&
        ZoneTransaction.current == null) {
      return Postgres.transaction(reads);
    }
    return reads();
  }

  /// The rows [statement] reads, from the replica when this query says
  /// so.
  Future<PostgresAnswer> _readRows(SqlStatement statement) =>
      _session.execute(statement, fromReplica: _state.fromReplica);

  /// The condition of this query with every condition [filter] writes.
  ///
  /// Throws an [ArgumentError] when [filter] writes no condition: an empty
  /// `where` would read as a bound on an update or a delete that touches
  /// every row.
  Condition _filtered(Filter<W> filter) =>
      _and(_condition, filter(_session.table.columns()).conditions);

  /// The `DISTINCT ON (...) ` of this query, or nothing.
  ///
  /// Throws a [StateError] when its columns do not open the order of the
  /// query, which Postgres requires so that the first row of each value is
  /// the one the order puts first.
  String _distinctOn() {
    final columns = _state.distinctOn;
    if (columns.isEmpty) return '';
    final leading = [
      for (final (column, _) in _order.take(columns.length)) column,
    ];
    if (leading.join(',') != columns.join(',')) {
      throw StateError(
        'distinctOn(${columns.join(', ')}) opens the order of the query: '
        'order by those columns first.',
      );
    }
    return 'DISTINCT ON (${columns.map(SqlIdentifier.quote).join(', ')}) ';
  }

  /// The state of this query sorted by the column [column] names after its
  /// order, [descending] or not, its null values placed by [nulls].
  _QueryState<T, W, U> _ordering(
    Field<W, Object?> Function(W o) column,
    bool descending,
    Nulls? nulls,
  ) {
    final name = column(_session.table.columns()).name;
    return _state.copyWith(
      order: [..._order, (name, descending)],
      nulls: nulls == null ? null : {..._state.nulls, name: nulls},
    );
  }

  /// The statement that reads the rows of this query, at most [limit] from
  /// [offset], after [prefix], such as `EXPLAIN `.
  SqlStatement _select({required int limit, int? offset, String prefix = ''}) {
    final statement = SqlStatement()
      ..write(
        '${prefix}SELECT ${_distinctOn()}${_session.rowExpression()} AS row FROM ',
      )
      ..writeIdentifier(_session.table.name)
      ..write(' AS ${TableSession.alias}');
    _writeWhere(statement);
    for (final (index, (column, descending)) in _order.indexed) {
      statement
        ..write(index == 0 ? ' ORDER BY ' : ', ')
        ..writeIdentifier(column)
        ..write(descending ? ' DESC' : ' ASC');
      if (_state.nulls[column] case final nulls?) {
        statement.write(nulls == Nulls.first ? ' NULLS FIRST' : ' NULLS LAST');
      }
    }
    statement
      ..write(' LIMIT ')
      ..writeParameter(limit);
    if (offset != null && offset > 0) {
      statement
        ..write(' OFFSET ')
        ..writeParameter(offset);
    }
    if (_state.lock case final lock?) {
      if (ZoneTransaction.current == null) {
        throw StateError(
          'A query that locks its rows runs inside Postgres.transaction: '
          'outside, the lock ends with its own statement.',
        );
      }
      statement.write(' ${lock.sql}');
    }
    return statement;
  }

  /// [count], a number of rows to read at once, checked to be from 1 to
  /// [maxRows].
  ///
  /// Throws an [ArgumentError] naming the argument [name] for a [count] out
  /// of bounds.
  static int _rowCount(int count, String name) {
    if (count < 1 || count > maxRows) {
      throw ArgumentError.value(count, name, 'must be 1 to $maxRows');
    }
    return count;
  }

  /// The statement that reads [expression] over the rows of this query,
  /// its order, limit and offset aside, followed by [close].
  SqlStatement _aggregate(String expression, {String close = ''}) {
    if (_state.distinctOn.isNotEmpty) {
      throw StateError(
        'An aggregate counts every row the query reaches, not the first of '
        'each distinctOn: read the rows, or group them with groupBy.',
      );
    }
    final statement = SqlStatement()
      ..write('SELECT $expression FROM ')
      ..writeIdentifier(_session.table.name)
      ..write(' AS ${TableSession.alias}');
    _writeWhere(statement);
    return statement..write(close);
  }

  /// Writes the `WHERE` of this query into [statement]: its conditions,
  /// [also], the rows the caller reaches, to write when [write], and the
  /// rows not marked deleted unless [withDeleted].
  void _writeWhere(
    SqlStatement statement, {
    Condition? also,
    bool withDeleted = false,
    bool write = false,
  }) {
    statement.system = _session.system;
    final conditions = [
      ?_condition,
      ?also,
      ?_session.reach(write: write),
      if (_session.table.schema.deletedAt case final column?
          when !_state.withDeleted && !withDeleted)
        NullCheck(column, isNull: true),
    ];
    if (conditions.isEmpty) return;
    statement.write(' WHERE ');
    Conjunction(conditions).writeTo(statement);
  }
}

/// [current] and every condition of [added], for a `where` on a query or
/// on a relation.
///
/// Throws an [ArgumentError] when [added] is empty: an empty `where` would
/// read as a filter that keeps nothing out, and as a bound on an update or
/// a delete that touches every row.
Condition _and(Condition? current, List<Condition> added) {
  if (added.isEmpty) {
    throw ArgumentError('A where holds at least one condition.');
  }
  final condition = added.length == 1 ? added.single : Conjunction(added);
  return current == null ? condition : current & condition;
}
