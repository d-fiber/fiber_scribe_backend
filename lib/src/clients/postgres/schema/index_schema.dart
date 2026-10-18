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

import 'package:meta/meta.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';

/// An index a table of `scribe.yaml` declares, written by the generator of
/// `scribe_cli` from its `indexes` or its `unique`.
///
/// The indexes that the Postgres driver adds on its own lead with a single column,
/// the owner, a reference or a column declared indexed. A read that filters
/// on two columns, sorts descending, or concerns only some rows needs an
/// index the declaration names, or Postgres scans the table.
///
/// It holds the columns in order, each ascending or descending, whether the
/// index is unique, and the condition of a partial index. [createSql]
/// writes the statement, and `Postgres.verify` creates the same index under
/// another name on a temporary copy of the table, then looks for its shape
/// among the indexes the table holds.
///
/// The generated code lists it in `TableSchema.indexes`:
///
/// ```dart
/// const index = IndexSchema([('owner_id', false), ('created_at', true)]);
///
/// index.createSql('orders');
/// // CREATE INDEX "orders_owner_id_created_at" ON "orders" ("owner_id", "created_at" DESC);
/// ```
@immutable
final class IndexSchema {
  /// The index of [columns], each with whether it is descending, over the
  /// rows that meet [where] when given, unique when [unique].
  const IndexSchema(this.columns, {this.unique = false, this.where});

  /// The columns, in order, each with whether it is descending; never
  /// empty, since the first one is the column the index leads.
  final List<(String, bool)> columns;

  /// Whether two rows may not hold the same values, among the rows of
  /// [where] when it is given.
  final bool unique;

  /// The SQL condition of the rows it holds, such as
  /// `"deleted_at" IS NULL`, or null for all.
  final String? where;

  /// The name of the index on [table]: the table and its columns, cut to
  /// the 63 bytes of a Postgres name with a hash of the whole kept.
  String nameOn(String table) => SqlIdentifier.bounded(
    [table, for (final (column, _) in columns) column].join('_'),
  );

  /// The statement that creates this index on [table], named [name], or
  /// [nameOn] of [table] when [name] is null.
  String createSql(String table, {String? name}) {
    final list = [
      for (final (column, descending) in columns)
        '${SqlIdentifier.quote(column)}${descending ? ' DESC' : ''}',
    ].join(', ');
    return 'CREATE ${unique ? 'UNIQUE ' : ''}INDEX '
        '${SqlIdentifier.quote(name ?? nameOn(table))} ON '
        '${SqlIdentifier.quote(table)} ($list)'
        '${where == null ? '' : ' WHERE $where'};';
  }
}
