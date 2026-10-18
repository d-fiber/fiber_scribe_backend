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

/// The primary key: the same columns as the model, in any order.
///
/// Its difference names both lists of columns and carries no SQL, since
/// changing a primary key touches every foreign key that points at it and
/// asks for a decision.
final class PrimaryKeyCheck extends TableCheck {
  /// The check of the primary key.
  const PrimaryKeyCheck();

  @override
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    TableSchema schema,
  ) async {
    final rows = await pool.execute(
      pg.Sql(
        'SELECT a.attname::text FROM pg_index i '
        'JOIN pg_class c ON c.oid = i.indrelid '
        'JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum = ANY (i.indkey) '
        r'WHERE c.relname = $1 AND c.relnamespace = current_schema()::regnamespace '
        'AND i.indisprimary',
        types: [pg.Type.text],
      ),
      parameters: [schema.name],
    );
    final actual = {for (final row in rows) row[0]! as String};
    final expected = schema.primaryKey.toSet();
    if (actual.length == expected.length && actual.containsAll(expected)) {
      return const [];
    }
    final found = actual.join(', ');
    final declared = expected.join(', ');
    return [
      SchemaDifference.note(
        'the primary key of ${schema.name} is ($found), the model says '
        '($declared).',
      ),
    ];
  }
}
