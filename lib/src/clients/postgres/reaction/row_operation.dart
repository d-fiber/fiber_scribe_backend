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

/// What a change did to a row, as Postgres names it in `TG_OP`.
enum RowOperation {
  /// A row was inserted.
  insert('INSERT', 4),

  /// A row was updated, and a column took another value.
  update('UPDATE', 16),

  /// A row was deleted.
  delete('DELETE', 8);

  /// The operation Postgres names [sql], whose trigger fires on the bit
  /// [triggerBit].
  const RowOperation(this.sql, this.triggerBit);

  /// The operation read from `TG_OP`.
  ///
  /// Throws an [ArgumentError] for an operation Postgres does not report to
  /// a row trigger.
  factory RowOperation.fromSql(String sql) => values.firstWhere(
    (operation) => operation.sql == sql,
    orElse: () => throw ArgumentError.value(sql, 'sql', 'is not an operation'),
  );

  /// The name Postgres gives this operation in `TG_OP`.
  final String sql;

  /// The bit of this operation in `pg_trigger.tgtype`, set on a trigger
  /// that fires after it.
  ///
  /// The installation compares the type of the installed trigger with the
  /// one the reactions need, and this is how Postgres stores it.
  final int triggerBit;
}

/// The key of the reactions to one operation on one table, `table:OPERATION`,
/// as the delivery compares `table_name || ':' || operation` in the outbox.
///
/// An instance claims, and records as declared, the keys of the reactions
/// it runs; a plain string would let a key be built another way somewhere
/// and silently match nothing.
///
/// ```dart
/// ReactionKey('orders', RowOperation.insert).text; // 'orders:INSERT'
/// ```
extension type const ReactionKey._(String text) {
  /// The key of the reactions to [operation] on [table].
  ReactionKey(String table, RowOperation operation)
    : text = '$table:${operation.sql}';
}
