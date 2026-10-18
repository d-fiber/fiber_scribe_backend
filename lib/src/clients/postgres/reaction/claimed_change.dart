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

part of 'reactions.dart';

/// A change the delivery claimed from the outbox, and the run of its
/// reaction.
///
/// The change is deleted only after its reaction succeeds, so a failure
/// between the two runs the reaction again rather than losing it; a failed
/// reaction is released for another attempt later, or marked failed after
/// its last one, the reason kept on the change. A change only watchers are
/// told of is [settled]: the claim deleted it, and a watcher that fails is
/// logged, with nothing to try again.
///
/// The delivery reads one from each row it claimed, runs it, then deletes
/// in one statement every change whose reaction succeeded:
///
/// ```dart
/// if (await _ClaimedChange.of(row).run(declared)) succeeded.add(id);
/// ```
final class _ClaimedChange {
  /// The change numbered [id], made by [operation] on [table] at [at],
  /// at its [attempts]th attempt, its rows [before] and [after].
  const _ClaimedChange({
    required this.id,
    required this.table,
    required this.operation,
    required this.attempts,
    required this.at,
    required this.before,
    required this.after,
    this.settled = false,
  });

  /// The change [row] holds, as `TriggerOutbox.claim` answers it.
  factory _ClaimedChange.of(Row row) => _ClaimedChange(
    id: row.get(const Column<int>('id')),
    table: row.get(const Column<String>('table_name')),
    operation: RowOperation.fromSql(row.get(const Column<String>('operation'))),
    attempts: row.get(const Column<int>('attempts')),
    at: row.get(const Column<DateTime>('created_at')),
    before: row.get(const Column<Map<String, Object?>?>('old_row')),
    after: row.get(const Column<Map<String, Object?>?>('new_row')),
    settled: row.get(const Column<bool>('settled')),
  );

  /// The longest error text a failed change keeps.
  static const int _errorLength = 2000;

  /// The number of the change in the outbox.
  final int id;

  /// The table changed.
  final String table;

  /// What the change did to the row.
  final RowOperation operation;

  /// How many times its reaction has been claimed, this one included.
  final int attempts;

  /// When the change was captured.
  final DateTime at;

  /// The row before the change, null for an insert.
  final Map<String, Object?>? before;

  /// The row after the change, null for a delete.
  final Map<String, Object?>? after;

  /// Whether the claim deleted the change already, one only watchers are
  /// told of.
  final bool settled;

  /// Runs the reaction [declared] holds for this change, and answers
  /// whether it succeeded, the change then to delete; records its failure
  /// otherwise.
  Future<bool> run(Map<String, TableReactions<Object?>> declared) async {
    try {
      final reactions =
          declared[table] ??
          (throw StateError('No reaction is declared on $table.'));
      await reactions.react(
        operation,
        id: id,
        at: at,
        before: before,
        after: after,
      );
    } on Object catch (error) {
      await _fail(error);
      return false;
    }
    return true;
  }

  /// Records that the reaction failed with [error]: another attempt later,
  /// or failed for good after `Reactions.maxAttempts`, or only a line of
  /// the log for a [settled] change, which is gone.
  Future<void> _fail(Object error) async {
    final text = '$error';
    final reason = text.length <= _errorLength
        ? text
        : text.substring(0, _errorLength);
    final fields = {
      'change': id,
      'table': table,
      'operation': operation.sql,
      'attempt': attempts,
      'reason': reason,
    };
    if (settled) {
      _log.warning('watcher failed, change dropped', fields: fields);
      return;
    }
    if (attempts >= Reactions.maxAttempts) {
      _log.error('reaction failed for good, change kept', fields: fields);
      await TriggerOutbox.markFailed(id, reason);
      return;
    }
    _log.warning('reaction failed, tried again later', fields: fields);
    await TriggerOutbox.retryLater(id, reason, Reactions.retryDelay(attempts));
  }
}
