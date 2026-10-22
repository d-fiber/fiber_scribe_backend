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

import 'package:engine/services.dart';
import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/protection/audit/audit_entry.dart';

/// The last [limit] changes of the row of [table] whose key is [key],
/// newest first.
///
/// A row changed more than [limit] times keeps its latest changes in the
/// answer, the ones an audit asks about first, rather than its earliest.
/// The changes are ordered by the identifier of `__audit__`, which grows
/// with each change of a row, since two changes of one row are serialized
/// by its lock.
///
/// The caller, `Postgres.history`, holds the proof that the history is read
/// past the owner filter, and journals it. [key] is compared, as the text
/// of its `toString`, with the `row_key` the trigger wrote, the key column of
/// the row as JSON text. An unknown [table] or [key] answers an empty
/// list.
Future<List<AuditEntry>> readHistory(
  String table,
  Object key,
  int limit,
) async {
  final answer = await Postgres.plain(
    'SELECT operation, actor, by_system, before, after, at FROM __audit__ '
    r'WHERE table_name = $1 AND row_key = $2 ORDER BY id DESC LIMIT $3',
    [table, '$key', limit],
    types: const [
      PostgresTypes.text,
      PostgresTypes.text,
      PostgresTypes.integer,
    ],
  );
  return [
    for (final row in answer)
      AuditEntry(
        operation: AuditOperation.fromSql(row[0]! as String),
        actor: row[1] as String?,
        bySystem: row[2]! as bool,
        before: row[3] as Map<String, Object?>?,
        after: row[4] as Map<String, Object?>?,
        at: row[5]! as DateTime,
      ),
  ];
}
