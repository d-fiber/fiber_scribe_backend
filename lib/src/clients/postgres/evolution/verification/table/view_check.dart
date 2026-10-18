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

/// A view: it exists, holds the columns of the model in their types, and,
/// when it is not materialized, reads with the rights of its caller.
///
/// A missing view comes with its `CREATE`, a column missing or of another
/// type with a `DROP` then the `CREATE`, since a view cannot change the type
/// of a column in place. A plain view without `security_invoker = true`
/// would read its tables with the rights of its owner, past their row-level
/// security, and comes with the `ALTER VIEW` that sets it.
final class ViewCheck extends TableCheck {
  /// The check of a view.
  const ViewCheck();

  @override
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    TableSchema schema,
  ) async {
    final view = schema.view!;
    final quoted = SqlIdentifier.quote(schema.name);
    final rows = await pool.execute(
      pg.Sql(
        'SELECT a.attname::text, format_type(a.atttypid, a.atttypmod), '
        "coalesce('security_invoker=true' = ANY (c.reloptions), false) "
        'FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid '
        r'WHERE c.relname = $1 AND c.relnamespace = current_schema()::regnamespace '
        r'AND c.relkind = $2::"char" AND a.attnum > 0 AND NOT a.attisdropped',
        types: [pg.Type.text, pg.Type.text],
      ),
      parameters: [schema.name, if (view.materialized) 'm' else 'v'],
    );
    final kind = view.materialized ? 'materialized view' : 'view';
    if (rows.isEmpty) {
      return [
        SchemaDifference(
          'the $kind ${schema.name} does not exist',
          schema.createSql,
        ),
      ];
    }
    final found = {
      for (final row in rows) row[0]! as String: row[1]! as String,
    };
    final rebuild =
        'DROP ${view.materialized ? 'MATERIALIZED VIEW' : 'VIEW'} $quoted;\n'
        '${schema.createSql}';
    final differences = <SchemaDifference>[];
    for (final column in schema.columns) {
      final type = found[column.name];
      if (type == column.catalogType) continue;
      final what = type == null
          ? 'has no column ${column.name}'
          : 'holds ${column.name} as $type, the model says ${column.catalogType}';
      differences.add(
        SchemaDifference('the $kind ${schema.name} $what', rebuild),
      );
    }
    if (!view.materialized && rows.first[2] != true) {
      differences.add(
        SchemaDifference(
          'the view ${schema.name} reads with the rights of its owner, past '
              'the row-level security of its tables',
          'ALTER VIEW $quoted SET (security_invoker = true);',
        ),
      );
    }
    return differences;
  }
}
