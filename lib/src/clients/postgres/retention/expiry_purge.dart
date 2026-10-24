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
import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/migrations.dart';
import 'package:scribe/src/clients/postgres/protection/owner/row_scope.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';

/// Removes the rows past their `expires`, and the changes of the history
/// past the `keep` of their `audited`, of every table registered with the
/// migrations, [batchSize] rows at a time, and answers how many of each it
/// removed, by table and by `__audit__:<table>` for a history.
///
/// The caller, `Postgres.purgeExpired`, holds the proof that the rows are
/// removed past the owner filter, and journals it.
///
/// Each batch is a `DELETE` in a transaction of its own, so that a backlog
/// of a million rows never holds its locks for long; inside a transaction
/// of the caller, every batch joins it instead. A table without `expires`
/// nor `audited` is skipped and absent from the answer. The history is
/// removed by the `at` of each change, the rows by their expiry column, both
/// against the clock of Postgres.
Future<Map<String, int>> purgeExpiredRows(int batchSize) async {
  final removed = <String, int>{};
  for (final schema in Migrations.tables) {
    final table = SqlIdentifier.quote(schema.name);
    if (schema.expiry case (final column, final after)?) {
      removed[schema.name] = await _removeInBatches(
        'DELETE FROM $table WHERE ctid = ANY(ARRAY(SELECT ctid FROM $table '
        'WHERE ${SqlIdentifier.quote(column)} < now() - '
        r"$1 * interval '1 second' LIMIT $2))",
        [after.inSeconds, batchSize],
        batchSize,
      );
    }
    if (schema.auditKeep case final keep?) {
      removed['__audit__:${schema.name}'] = await _removeInBatches(
        historyPurgeSql,
        [keep.inSeconds, batchSize, schema.name],
        batchSize,
      );
    }
  }
  return removed;
}

/// The statement that removes at most `$2` changes of the history of the
/// table `$3` older than `$1` seconds, by the clock of Postgres.
///
/// It reads them through the index of `__audit__` on the table and the
/// time, `__audit_table_at__`, and in no order: a batch removes whichever
/// changes past the `keep` it finds first. Ordered by `id`, Postgres walks
/// the key of every change of every table to find the first old ones of
/// one table, and a batch costs what the whole history weighs.
@internal
const String historyPurgeSql =
    'DELETE FROM __audit__ WHERE id = ANY(ARRAY(SELECT id FROM __audit__ '
    r"WHERE table_name = $3 AND at < now() - $1 * interval '1 second' "
    r'LIMIT $2))';

/// Runs [sql] with [parameters], which remove at most [batchSize] rows,
/// until it removes fewer, and answers how many it removed in all.
///
/// Each run is a statement under `RowScope.system`, so the row-level
/// security lets every row through, in a transaction of its own, or in the
/// one of the current zone when there is one.
Future<int> _removeInBatches(
  String sql,
  List<Object?> parameters,
  int batchSize,
) async {
  var total = 0;
  while (true) {
    final result = await Postgres.execute(
      sql,
      parameters,
      scope: const RowScope.system(),
    );
    total += result.affectedRows;
    if (result.affectedRows < batchSize) return total;
  }
}
