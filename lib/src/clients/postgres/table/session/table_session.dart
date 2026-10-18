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

import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart' as pg;
import 'package:scribe/src/clients/postgres/codec/column_limits.dart';
import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/errors/sql_state.dart';
import 'package:scribe/src/clients/postgres/errors/write_failure.dart';
import 'package:scribe/src/clients/postgres/protection/owner/owner_scope.dart';
import 'package:scribe/src/clients/postgres/protection/owner/row_scope.dart';
import 'package:scribe/src/clients/postgres/reaction/reactions.dart';
import 'package:scribe/src/clients/postgres/schema/column_schema.dart';
import 'package:scribe/src/clients/postgres/schema/policy_schema.dart';
import 'package:scribe/src/clients/postgres/sql/row_json.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/clients/postgres/sql/sql_statement.dart';
import 'package:scribe/src/clients/postgres/table/condition/condition.dart';
import 'package:scribe/src/clients/postgres/table/field/field.dart';
import 'package:scribe/src/clients/postgres/table/query/query.dart';
import 'package:scribe/src/clients/postgres/table/table.dart';
import 'package:scribe/src/clients/postgres/table/updates.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/refusal.dart';
import 'package:scribe/src/types/models/json_model.dart';
import 'package:scribe/src/types/scope/caller.dart';
import 'package:scribe/src/types/scope/request_scope.dart';
import 'package:scribe/src/types/scope/system.dart';

part 'table_access.dart';
part 'writes/keyed_writes.dart';
part 'writes/row_inserts.dart';
part 'writes/row_upserts.dart';
part 'writes/versioned_writes.dart';
part 'writes/write_rules.dart';

/// A table bound to where its queries run and to how they are filtered.
///
/// A cron, a queue job or a trigger serves no account, so the owner filter of
/// a [TableClient], which reads the caller of the request, would reach no row for
/// it. Lifting the filter takes a `System` proof, and the session
/// keeps that proof, so every query it starts runs past the filter and is
/// recorded as such, without a flag passed to each call.
///
/// A session offers the same queries and writes as [TableClient], which builds a
/// session filtered by owner for each of its calls. A session past the
/// filter is obtained from a [TableClient] by `unscoped(system)`, and it is
/// immutable. Its queries run inside the transaction of the current zone
/// when there is one. Every write checks its values against their columns,
/// and fills or checks the owner of each row, before anything is sent.
///
/// Code that serves no account takes it once and runs its queries on it:
///
/// ```dart
/// final orders = orderTable.unscoped(system);
/// final stale = await orders
///     .where((o) => o.status.eq('open')..createdAt.lt(cutoff))
///     .get();
/// await orders.deleteEach([for (final order in stale) order.id]);
/// ```
final class TableSession<
  T extends JsonModel,
  K extends Object,
  W extends Where<W>,
  U extends Updates<U>,
  D extends Object
>
    extends _TableAccess<T, K, W, U, D>
    with
        _RowInserts<T, K, W, U, D>,
        _RowUpserts<T, K, W, U, D>,
        _KeyedWrites<T, K, W, U, D>,
        _VersionedWrites<T, K, W, U, D> {
  /// A session of [table] on the shared pool, filtered by owner.
  @internal
  TableSession(TableClient<T, K, W, U, D> table) : this._(table, null);

  /// A session of [table], past the owner filter when [system] is given.
  TableSession._(super.table, super.system);

  /// The most rows one [insertAll], [upsertAll], [updateEach] or
  /// [deleteEach] takes, and one batch of [importAll] at most.
  static const int maxBatch = 1000;

  /// The alias every statement gives the table, which `to_jsonb` reads the
  /// row through.
  @internal
  static const String alias = SqlStatement.tableAlias;

  /// This session without the owner filter, for code that [system] proves
  /// serves no account.
  @internal
  TableSession<T, K, W, U, D> withoutOwnerFilter(System system) =>
      TableSession._(table, system);

  @override
  Query<T, W, U> get all => Query(this);

  /// The rows that match every condition [filter] writes.
  FilteredQuery<T, W, U> where(Filter<W> filter) => all.where(filter);

  /// The row whose key is [id], or `null`.
  Future<T?> find(K id) => all.whereKey(table.keyValues(id)).one();

  /// The `invalid` refusal of [error], a value its column cannot hold,
  /// naming the field.
  @internal
  static Refusal refusalOf(ColumnValueError error) =>
      Refusal.invalid('${error.field} ${error.message}', field: error.field);

  /// [value] as JSON, a [DateTime] as an ISO 8601 string in UTC and a
  /// nested [JsonModel] by its own `toJson`.
  ///
  /// Throws a [JsonUnsupportedObjectError] for any other value JSON cannot
  /// write.
  @internal
  static String encodeJson(Object? value) => jsonEncode(
    value,
    toEncodable: (item) => switch (item) {
      DateTime() => item.toUtc().toIso8601String(),
      JsonModel() => item.toJson(),
      _ => throw JsonUnsupportedObjectError(item),
    },
  );
}
