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

import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/reaction/change_backlog.dart';
import 'package:scribe/src/clients/postgres/reaction/row_operation.dart';
import 'package:scribe/src/clients/postgres/sql/raw/column.dart';
import 'package:scribe/src/clients/postgres/sql/raw/row.dart';

/// The statements on `__trigger_outbox__`, the table where each change
/// waits for its reaction.
///
/// The capture of a table inserts a change in the same transaction as the
/// write, the delivery claims, deletes and retries changes, and the
/// installation deletes those no release reacts to. Every statement the
/// server sends to the outbox is here, so that the meaning of its columns,
/// `claimed_until`, `next_attempt_at`, `failed_at`, lives in one place.
///
/// The delivery claims a batch, then settles each change it ran:
///
/// ```dart
/// final rows = await TriggerOutbox.claim(keys, lease: lease, limit: 50);
/// await TriggerOutbox.deleteAll([id]); // their reactions succeeded
/// ```
abstract final class TriggerOutbox {
  /// The name of the outbox table, in the current schema.
  static const String table = '__trigger_outbox__';

  /// Claims at most [limit] due changes whose reaction key is one of
  /// [keys], for [lease], counting one more attempt on each, and answers
  /// them oldest first; deletes at once those whose key is one of
  /// [settled].
  ///
  /// A change is due when it is not failed, its next attempt has come and
  /// no live claim holds it. `FOR UPDATE SKIP LOCKED` keeps two instances
  /// from claiming the same change. A change of a key in [settled], one
  /// only a watcher is told of, is never tried again, so it leaves the
  /// outbox in the statement that claims it: one write and no round trip
  /// more, where a claim then a delete cost two of each. Each row holds
  /// `id`, `table_name`, `operation`, `old_row`, `new_row`, `created_at`,
  /// `attempts` and `settled`, true for a change already deleted.
  static Future<List<Row>> claim(
    List<ReactionKey> keys, {
    required List<ReactionKey> settled,
    required Duration lease,
    required int limit,
  }) => Postgres.internalSql(
    'WITH due AS (SELECT id FROM $table '
    'WHERE failed_at IS NULL AND next_attempt_at <= now() '
    'AND (claimed_until IS NULL OR claimed_until < now()) '
    r"AND table_name || ':' || operation = ANY($1::text[]) "
    'ORDER BY id LIMIT $limit FOR UPDATE SKIP LOCKED), '
    'settled AS (DELETE FROM $table o USING due WHERE o.id = due.id '
    r"AND o.table_name || ':' || o.operation = ANY($2::text[]) "
    'RETURNING o.id, o.table_name, o.operation, o.old_row, o.new_row, '
    'o.created_at, o.attempts + 1 AS attempts, true AS settled), '
    'claimed AS (UPDATE $table o SET '
    "claimed_until = now() + interval '${lease.inSeconds} seconds', "
    'attempts = o.attempts + 1 FROM due WHERE o.id = due.id '
    r"AND NOT (o.table_name || ':' || o.operation = ANY($2::text[])) "
    'RETURNING o.id, o.table_name, o.operation, o.old_row, o.new_row, '
    'o.created_at, o.attempts, false AS settled) '
    'SELECT * FROM settled UNION ALL SELECT * FROM claimed ORDER BY id',
    [_texts(keys), _texts(settled)],
  );

  /// Deletes the changes [ids], whose reactions succeeded, in one
  /// statement; does nothing for an empty list.
  ///
  /// The delivery settles a whole batch at once, one round trip where a
  /// statement per change would cost as many as the batch holds.
  static Future<void> deleteAll(List<int> ids) async {
    if (ids.isEmpty) return;
    await Postgres.internalSql(
      'DELETE FROM $table WHERE id = ANY(\$1::bigint[])',
      [ids],
    );
  }

  /// Releases the change [id], whose reaction failed with [reason], until
  /// [delay] from now.
  static Future<void> retryLater(int id, String reason, Duration delay) =>
      Postgres.internalSql(
        'UPDATE $table SET claimed_until = NULL, last_error = \$2, '
        r"next_attempt_at = now() + $3 * interval '1 millisecond' "
        r'WHERE id = $1',
        [id, reason, delay.inMilliseconds],
      );

  /// Marks the change [id] failed with [reason], so that no delivery
  /// claims it until [retryFailed].
  static Future<void> markFailed(int id, String reason) => Postgres.internalSql(
    'UPDATE $table SET failed_at = now(), last_error = \$2, '
    r'claimed_until = NULL WHERE id = $1',
    [id, reason],
  );

  /// How many changes wait, since when, and how many failed, each count
  /// stopping at [countLimit] so that a large outbox is not walked whole.
  static Future<ChangeBacklog> backlog({required int countLimit}) async {
    final row = (await Postgres.internalSql(
      'SELECT (SELECT count(*) FROM (SELECT FROM $table '
      'WHERE failed_at IS NULL LIMIT $countLimit) w)::int AS waiting, '
      '(SELECT created_at FROM $table WHERE failed_at IS NULL '
      'ORDER BY id LIMIT 1) AS oldest, '
      '(SELECT count(*) FROM (SELECT FROM $table '
      'WHERE failed_at IS NOT NULL LIMIT $countLimit) f)::int AS failed',
    )).single;
    return ChangeBacklog(
      waiting: row.get(const Column<int>('waiting')),
      oldest: row.get(const Column<DateTime?>('oldest')),
      failed: row.get(const Column<int>('failed')),
    );
  }

  /// Gives every failed change its attempts again, due now, and answers
  /// how many.
  ///
  /// The count is made by Postgres, so that a million failed changes
  /// answer one row rather than a million identifiers.
  static Future<int> retryFailed() async => _count(
    await Postgres.internalSql(
      'WITH retried AS (UPDATE $table SET failed_at = NULL, attempts = 0, '
      'next_attempt_at = now(), claimed_until = NULL '
      'WHERE failed_at IS NOT NULL RETURNING 1) '
      'SELECT count(*)::int AS n FROM retried',
    ),
  );

  /// Deletes every change whose reaction key is none of [keys], those no
  /// release reacts to any more, and answers how many.
  static Future<int> deleteUnwatched(List<ReactionKey> keys) async => _count(
    await Postgres.internalSql(
      "WITH deleted AS (DELETE FROM $table WHERE table_name || ':' || "
      r'operation <> ALL($1::text[]) RETURNING 1) '
      'SELECT count(*)::int AS n FROM deleted',
      [_texts(keys)],
    ),
  );

  /// The count `n` that the single row of [rows] holds.
  static int _count(List<Row> rows) => rows.single.get(const Column<int>('n'));

  /// The text of each of [keys], the array the statements compare with.
  static List<String> _texts(List<ReactionKey> keys) => [
    for (final key in keys) key.text,
  ];
}
