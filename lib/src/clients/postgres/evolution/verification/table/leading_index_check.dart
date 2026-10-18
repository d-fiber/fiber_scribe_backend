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

part of '../verification.dart';

/// The columns reads filter on, the owner, the group, a reference, one
/// declared indexed or the one rows expire from: each leads an index, or
/// every such read scans the table.
///
/// An index counts when the column is its first, whatever follows, unique,
/// partial or not. A missing one comes with the `CREATE INDEX` the model writes for
/// that column.
final class LeadingIndexCheck extends TableCheck {
  /// The check of the leading indexes.
  const LeadingIndexCheck();

  @override
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    TableSchema schema,
  ) async => [
    for (final column in schema.leadingColumns)
      ...await _of(pool, schema, column),
  ];

  /// The difference of [column] of [schema], when it leads no index.
  static Future<List<SchemaDifference>> _of(
    pg.Session session,
    TableSchema schema,
    String column,
  ) async {
    final rows = await session.execute(
      pg.Sql(
        'SELECT 1 FROM pg_index i JOIN pg_class c ON c.oid = i.indrelid '
        'JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum = i.indkey[0] '
        r'WHERE c.relname = $1 AND c.relnamespace = current_schema()::regnamespace '
        r'AND a.attname = $2',
        types: [pg.Type.text, pg.Type.text],
      ),
      parameters: [schema.name, column],
    );
    if (rows.isNotEmpty) return const [];
    final referenced = schema.columns
        .where((candidate) => candidate.name == column)
        .firstOrNull
        ?.references;
    final role = column == schema.scopeColumn
        ? 'holds the owner of each row'
        : referenced != null
        ? 'references ${referenced.table}, which include and a cascade read '
              'by,'
        : column == schema.expiry?.$1
        ? 'is the column its rows expire from, which purgeExpired deletes by,'
        : 'is declared indexed';
    final difference = SchemaDifference(
      '${schema.name}.$column $role and leads no index, so every read '
      'filtered on it scans the table',
      schema.ownerIndexSql(column),
    );
    return [difference];
  }
}
