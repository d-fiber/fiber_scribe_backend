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

/// The foreign keys: each `Ref` of a column, and each foreign key of
/// several columns the model declares.
///
/// A foreign key of one column counts when it goes from that column to the
/// column of the `Ref`, whatever its name and its `ON DELETE`. A missing
/// one comes with its `ALTER TABLE ... ADD FOREIGN KEY`. A foreign key the
/// database has and the model does not declare is no difference.
final class ReferenceCheck extends TableCheck {
  /// The check of the foreign keys.
  const ReferenceCheck();

  @override
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    TableSchema schema,
  ) async {
    final rows = await pool.execute(
      pg.Sql(
        'SELECT a.attname::text, f.relname::text, fa.attname::text '
        'FROM pg_constraint k '
        'JOIN pg_class c ON c.oid = k.conrelid '
        'JOIN pg_class f ON f.oid = k.confrelid '
        'JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum = k.conkey[1] '
        'JOIN pg_attribute fa ON fa.attrelid = f.oid AND fa.attnum = k.confkey[1] '
        r"WHERE k.contype = 'f' AND c.relname = $1 "
        'AND c.relnamespace = current_schema()::regnamespace '
        'AND cardinality(k.conkey) = 1',
        types: [pg.Type.text],
      ),
      parameters: [schema.name],
    );
    final actual = {
      for (final row in rows) '${row[0]}>${row[1]}.${row[2]}',
    };
    final differences = <SchemaDifference>[];
    if (schema.foreignKeys.isNotEmpty) {
      final composite = await _composite(pool, schema.name);
      for (final key in schema.foreignKeys) {
        if (composite.contains(key.shape)) continue;
        differences.add(
          SchemaDifference(
            '${schema.name} has no foreign key (${key.columns.join(', ')}) to '
                '${key.table}',
            'ALTER TABLE ${SqlIdentifier.quote(schema.name)} ADD ${key.sql};',
          ),
        );
      }
    }
    for (final column in schema.columns) {
      final ref = column.references;
      if (ref == null ||
          actual.contains('${column.name}>${ref.table}.${ref.column}')) {
        continue;
      }
      final table = SqlIdentifier.quote(schema.name);
      final target =
          '${SqlIdentifier.quote(ref.table)} (${SqlIdentifier.quote(ref.column)})';
      differences.add(
        SchemaDifference(
          '${schema.name}.${column.name} has no foreign key to '
              '${ref.table}.${ref.column}',
          'ALTER TABLE $table ADD FOREIGN KEY '
              '(${SqlIdentifier.quote(column.name)}) REFERENCES $target;',
        ),
      );
    }
    return differences;
  }

  /// The foreign keys of several columns of [table], each as its
  /// `CompositeForeignKey.shape`.
  static Future<Set<String>> _composite(
    pg.Session session,
    String table,
  ) async {
    String names(String keys, String relation) =>
        "SELECT string_agg(a.attname::text, ',' ORDER BY u.i) FROM unnest($keys) "
        'WITH ORDINALITY u(n, i) JOIN pg_attribute a ON a.attrelid = $relation '
        'AND a.attnum = u.n';
    final rows = await session.execute(
      pg.Sql(
        'SELECT (${names('k.conkey', 'k.conrelid')}), f.relname::text, '
        '(${names('k.confkey', 'k.confrelid')}) '
        'FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid '
        'JOIN pg_class f ON f.oid = k.confrelid '
        r"WHERE k.contype = 'f' AND c.relname = $1 "
        'AND c.relnamespace = current_schema()::regnamespace '
        'AND cardinality(k.conkey) > 1',
        types: [pg.Type.text],
      ),
      parameters: [table],
    );
    return {for (final row in rows) '${row[0]}>${row[1]}.${row[2]}'};
  }
}
