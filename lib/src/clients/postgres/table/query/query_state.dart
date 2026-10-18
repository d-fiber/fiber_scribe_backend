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

/// What a query holds, whatever its step.
@immutable
final class _QueryState<
  T extends JsonModel,
  W extends Where<W>,
  U extends Updates<U>
> {
  /// The state of a query on [session], with every row and no order until
  /// a step says otherwise.
  const _QueryState(
    this.session, {
    this.condition,
    this.order = const [],
    this.limit,
    this.offset,
    this.lock,
    this.withDeleted = false,
    this.fromReplica = false,
    this.nulls = const {},
    this.distinctOn = const [],
  });

  /// The session the query runs on.
  final TableSession<T, Object, W, U, Object> session;

  /// The condition the rows meet, or null for every row.
  final Condition? condition;

  /// The columns the rows are sorted by, each descending or not, in order.
  final List<(String, bool)> order;

  /// The place of the null values in the order of each column that says
  /// it; the order of Postgres for the others, last when ascending.
  final Map<String, Nulls> nulls;

  /// The columns of which only the first row of each distinct value is
  /// kept, in the order of the query; empty to keep every row.
  final List<String> distinctOn;

  /// The most rows read, 1 to [QueryBase.maxRows], or null for the bound
  /// of [QueryBase.maxRows] that throws past it.
  final int? limit;

  /// The rows skipped before the first one read, or null for none.
  final int? offset;

  /// The lock the rows read take, or null.
  final RowLock? lock;

  /// Whether the rows marked deleted are reached as well.
  final bool withDeleted;

  /// Whether the reads go to the replica.
  final bool fromReplica;

  /// This state, with each value given in place of its own.
  ///
  /// A null argument keeps the value of this state, so a step cannot clear
  /// a value it was given: a query that should hold less starts again from
  /// the table.
  _QueryState<T, W, U> copyWith({
    Condition? condition,
    List<(String, bool)>? order,
    int? limit,
    int? offset,
    RowLock? lock,
    bool? withDeleted,
    bool? fromReplica,
    Map<String, Nulls>? nulls,
    List<String>? distinctOn,
  }) => _QueryState(
    session,
    condition: condition ?? this.condition,
    order: order ?? this.order,
    limit: limit ?? this.limit,
    offset: offset ?? this.offset,
    lock: lock ?? this.lock,
    withDeleted: withDeleted ?? this.withDeleted,
    fromReplica: fromReplica ?? this.fromReplica,
    nulls: nulls ?? this.nulls,
    distinctOn: distinctOn ?? this.distinctOn,
  );
}

/// Where the rows with a null value go in an order.
///
/// Postgres puts null values last in an ascending order and first in a
/// descending one, so a list sorted by a date that may be missing, newest
/// first, opens with every row that has no date. Saying where they go keeps
/// them out of the way without a second query.
///
/// It is written `NULLS FIRST` or `NULLS LAST` after the column in the
/// `ORDER BY`; without it, the order of Postgres holds.
///
/// It goes to `order`, next to the column that may be null.
///
/// ```dart
/// final rows = await orderTable.all
///     .order((o) => o.note, descending: true, nulls: Nulls.last)
///     .limit(20)
///     .get();
/// ```
enum Nulls {
  /// Before every value.
  first,

  /// After every value.
  last,
}

/// The lock a query takes on the rows it reads, until its transaction ends.
enum RowLock {
  /// Locks the rows read, waiting for those another transaction holds.
  forUpdate('FOR UPDATE OF t'),

  /// Locks the rows read and passes over those another transaction holds.
  skipLocked('FOR UPDATE OF t SKIP LOCKED');

  /// A lock written [sql] at the end of the query.
  const RowLock(this.sql);

  /// The locking clause in SQL.
  final String sql;
}
