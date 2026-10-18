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

import 'package:postgres/postgres.dart' as pg;
import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/migrations.dart';
import 'package:scribe/src/clients/postgres/protection/encryption/column_keys.dart';
import 'package:scribe/src/clients/postgres/protection/owner/row_scope.dart';
import 'package:scribe/src/clients/postgres/schema/table_schema.dart';
import 'package:scribe/src/clients/postgres/sql/row_json.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';

/// Every row that the account [ownerId] owns, table by table, a thousand
/// rows at a time in the order of the key, without its secrets and
/// decrypted.
///
/// The caller, `Postgres.exportOwner`, holds the proof that the rows are
/// read past the owner filter, and journals it.
///
/// Only the tables registered with [Migrations] that have both an owner
/// column and a primary key are read; a table shared through `@Members`,
/// whose rows belong to a group, is not. Each row comes as `to_jsonb`, with
/// each `numeric` column as text so that no digit is lost. The pages follow
/// the whole primary key, compared as a row, so a composite key whose first
/// column repeats across a page boundary loses no row, and a row inserted
/// meanwhile with a key already passed is not exported.
///
/// ```dart
/// await for (final (table, row) in exportOwnerRows(customerId)) {
///   archive.add(table, row);
/// }
/// ```
Stream<(String, Map<String, Object?>)> exportOwnerRows(String ownerId) async* {
  for (final schema in Migrations.tables) {
    final owner = schema.owner;
    final keys = [
      for (final key in schema.primaryKey) 't.${SqlIdentifier.quote(key)}',
    ];
    if (owner == null || keys.isEmpty) continue;
    final table = SqlIdentifier.quote(schema.name);
    final keyList = keys.join(', ');
    final pastKey =
        '($keyList) > '
        '(${[for (var i = 0; i < keys.length; i++) '\$${i + 2}'].join(', ')})';
    final row = rowJsonSql('t', {
      for (final column in schema.textColumns)
        column: textValueSql('t', column),
    });
    List<Object?>? after;
    while (true) {
      final rows = await Postgres.execute(
        pg.Sql(
          'SELECT $row AS row, $keyList FROM $table AS t '
          'WHERE t.${SqlIdentifier.quote(owner)} = \$1'
          '${after == null ? '' : ' AND $pastKey'} '
          'ORDER BY $keyList LIMIT $_pageSize',
          types: List.filled(1 + (after?.length ?? 0), pg.Type.unspecified),
        ),
        [ownerId, ...?after],
        scope: const RowScope.system(),
      );
      for (final found in rows) {
        yield (
          schema.name,
          _exported(schema, found[0]! as Map<String, Object?>),
        );
      }
      if (rows.length < _pageSize) break;
      after = rows.last.sublist(1);
    }
  }
}

/// How many rows [exportOwnerRows] reads in one statement, a thousand.
const _pageSize = 1000;

/// [row] as an export gives it: without its secrets, decrypted.
///
/// A column declared `secret`, such as a password hash, is left out; a
/// column declared `encrypted` is decrypted with the key of its table and
/// column, since the person it is about receives it.
Map<String, Object?> _exported(
  TableSchema schema,
  Map<String, Object?> row,
) => {
  for (final column in schema.columns)
    if (!column.secret)
      column.name: column.encrypted && row[column.name] != null
          ? pgDecrypt(row[column.name], '${schema.name}.${column.name}')
          : row[column.name],
};
