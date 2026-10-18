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

/// The columns of the table: each one the model reads exists, with the
/// type `format_type` names and the same `NOT NULL`.
///
/// A column the model does not know is a difference only when it refuses
/// null and has no default, since every insert of the model would then
/// fail.
final class ColumnsCheck extends TableCheck {
  /// The check of the columns.
  const ColumnsCheck();

  @override
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    TableSchema schema,
  ) async {
    final table = schema.name;
    final columns = await pool.execute(
      pg.Sql(
        'SELECT a.attname::text, format_type(a.atttypid, a.atttypmod), a.attnotnull, '
        "(a.atthasdef OR a.attidentity <> '' OR a.attgenerated <> '') "
        'FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid '
        r'WHERE c.relname = $1 AND c.relnamespace = current_schema()::regnamespace '
        "AND c.relkind IN ('r', 'p') AND a.attnum > 0 AND NOT a.attisdropped",
        types: [pg.Type.text],
      ),
      parameters: [table],
    );
    final found = {
      for (final row in columns)
        row[0]! as String: (
          type: row[1]! as String,
          notNull: row[2]! as bool,
          hasDefault: row[3]! as bool,
        ),
    };
    final quoted = SqlIdentifier.quote(table);
    final differences = <SchemaDifference>[];
    for (final column in schema.columns) {
      final actual = found[column.name];
      if (actual == null) {
        differences.add(
          SchemaDifference(
            '$table.${column.name} does not exist',
            'ALTER TABLE $quoted ADD COLUMN ${column.definition};',
          ),
        );
        continue;
      }
      if (actual.type != column.catalogType) {
        differences.add(
          SchemaDifference(
            '$table.${column.name} is ${actual.type}, the model says '
                '${column.catalogType}',
            'ALTER TABLE $quoted ALTER COLUMN '
                '${SqlIdentifier.quote(column.name)} TYPE ${column.sqlType};',
          ),
        );
      }
      final notNull = column.notNull || column.primary;
      if (actual.notNull != notNull) {
        differences.add(
          SchemaDifference(
            '$table.${column.name} ${actual.notNull ? 'refuses' : 'accepts'} '
                'null, the model ${notNull ? 'does not allow it' : 'allows it'}',
            'ALTER TABLE $quoted ALTER COLUMN '
                '${SqlIdentifier.quote(column.name)} '
                '${notNull ? 'SET' : 'DROP'} NOT NULL;',
          ),
        );
      }
    }
    final known = {for (final column in schema.columns) column.name};
    for (final MapEntry(key: name, value: actual) in found.entries) {
      if (!known.contains(name) && actual.notNull && !actual.hasDefault) {
        differences.add(
          SchemaDifference.note(
            '$table.$name refuses null without a default, and the model does '
            'not write it, so every insert fails.',
          ),
        );
      }
    }
    return differences;
  }
}
