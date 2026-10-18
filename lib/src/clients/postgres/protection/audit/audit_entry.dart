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

/// What a change of an audited row was.
///
/// A history read as text would let a typo such as `'UPDTE'` compare unequal
/// to every entry without a word, while an enum makes the switch over the
/// changes exhaustive.
///
/// Each value matches the `TG_OP` the trigger `__audit_row__()` writes in the
/// `operation` column of `__audit__`, `INSERT`, `UPDATE` or `DELETE`.
///
/// Each entry of a history carries one, which a caller filters on:
///
/// ```dart
/// final changes = await Postgres.history(system, 'orders', order.id);
/// final edits = changes.where((c) => c.operation == AuditOperation.update);
/// ```
enum AuditOperation {
  /// The row was inserted.
  insert,

  /// The row was updated.
  update,

  /// The row was deleted.
  delete;

  /// The operation `__audit__` writes as [sql].
  ///
  /// Throws an [ArgumentError] for any text but `INSERT`, `UPDATE` and
  /// `DELETE`, which the check constraint of the column already refuses.
  ///
  /// ```dart
  /// AuditOperation.fromSql('UPDATE'); // AuditOperation.update
  /// ```
  static AuditOperation fromSql(String sql) => switch (sql) {
    'INSERT' => insert,
    'UPDATE' => update,
    'DELETE' => delete,
    _ => throw ArgumentError.value(sql, 'sql', 'not an operation'),
  };
}

/// One change of a row of an audited table, as its trigger wrote it.
///
/// A table declared `audited` keeps who changed each row, when, and from what
/// to what, for a support request, a dispute or an investigation. The trigger
/// writes it inside Postgres, so a change made through raw SQL or a migration
/// is recorded too, and the application cannot forget it.
///
/// An entry holds the operation, the account behind it or null, whether it
/// ran past the owner filter, and the row before and after as JSON, without
/// the columns declared `secret`. An `UPDATE` that changes no column writes
/// no entry. The changes past the `keep` of `audited` are removed by
/// `Postgres.purgeExpired`.
///
/// The history of one row comes back newest change first:
///
/// ```dart
/// final changes = await Postgres.history(system, 'orders', orderId);
/// for (final change in changes) {
///   print('${change.at} ${change.operation.name} by ${change.actor ?? 'system'}');
/// }
/// ```
@immutable
final class AuditEntry {
  /// The change [operation], made by [actor] or past the owner filter when
  /// [bySystem], from [before] to [after], at [at].
  const AuditEntry({
    required this.operation,
    required this.actor,
    required this.bySystem,
    required this.before,
    required this.after,
    required this.at,
  });

  /// What the change was.
  final AuditOperation operation;

  /// The account of the caller who made the change, or null when no
  /// account was signed in, such as a cron or a job.
  final String? actor;

  /// Whether the change ran past the owner filter, proved by a `System`.
  final bool bySystem;

  /// The row before the change, its secret columns left out; null for an
  /// insert.
  final Map<String, Object?>? before;

  /// The row after the change, its secret columns left out; null for a
  /// delete.
  final Map<String, Object?>? after;

  /// When the change was made, by the clock of Postgres.
  final DateTime at;
}
