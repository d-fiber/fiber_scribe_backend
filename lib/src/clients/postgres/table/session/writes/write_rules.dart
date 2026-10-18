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

part of '../table_session.dart';

/// The refusal of a write on a row of another owner, or on a table where the
/// caller may write no row.
const Refusal _notYours = Refusal.denied(
  'the row belongs to someone else',
);

/// Checks that one write of [length] rows stays within
/// [TableSession.maxBatch], the rows of one statement.
///
/// Throws an [ArgumentError] naming the argument [name] past it.
void _requireBatch(int length, String name) {
  if (length <= TableSession.maxBatch) return;
  throw ArgumentError.value(length, name, 'at most ${TableSession.maxBatch}');
}

/// The columns [rows] write, each name checked.
///
/// Throws an [ArgumentError] when no column is written, or when two rows
/// write different columns.
List<String> _set(List<Map<String, Object?>> rows) {
  final columns = [for (final name in rows.first.keys) columnName(name)];
  if (columns.isEmpty) {
    throw ArgumentError('A row to write sets at least one column.');
  }
  for (final row in rows) {
    if (row.length != columns.length || !columns.every(row.containsKey)) {
      throw ArgumentError('Every row of one insert writes the same columns.');
    }
  }
  return columns;
}

/// The refusal that rolls back the transaction of a write of several rows
/// when one of them is refused.
final class _Refused implements Exception {
  /// The refusal [refusal] of the whole write.
  const _Refused(this.refusal);

  /// What the caller is answered.
  final Refusal refusal;
}
