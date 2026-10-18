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
import 'package:scribe/src/types/models/json_model.dart';
import 'package:scribe/src/types/scope/system.dart';

/// A change of one row of a table, as a reaction receives it: a row
/// created, updated or deleted.
///
/// A reaction runs after the transaction that made the change commits, on
/// any instance, possibly more than once and not in the order of the
/// changes, so it keys on [id] to do its work once. Its cases say what each
/// change carries: [CreatedRow] and [DeletedRow] the row, [UpdatedRow] the
/// row before and after.
///
/// A table hands each case to the reaction declared for it:
///
/// ```dart
/// orderTable.onUpdated((change) async {
///   if (change.changed((o) => o.status)) await notify(change.after);
/// });
/// ```
@immutable
sealed class RowChange<T> {
  /// The change numbered [id], made at [at].
  const RowChange({required this.id, required this.at});

  /// The number Postgres gave the change, unique and increasing with time,
  /// which a reaction keys on to do its work once.
  final int id;

  /// When the transaction that made the change started, in UTC.
  final DateTime at;

  /// The proof that the reaction serves no account, which lets it read and
  /// write an owned table past its owner filter, journaled as
  /// `trigger:<id>`.
  ///
  /// ```dart
  /// await lineTable.unscoped(change.system).where(...).delete();
  /// ```
  System get system => System.trusted('trigger:$id');
}

/// A row inserted into a table.
final class CreatedRow<T> extends RowChange<T> {
  /// The row [row], inserted by the change numbered [id] at [at].
  const CreatedRow({required super.id, required super.at, required this.row});

  /// The row as it was inserted, read as the model of its table.
  final T row;
}

/// A row of a table updated, at least one of its columns taking another
/// value.
final class UpdatedRow<T> extends RowChange<T> {
  /// The row as it was [before] and is [after] the change numbered [id].
  const UpdatedRow({
    required super.id,
    required super.at,
    required this.before,
    required this.after,
  });

  /// The row before the update.
  final T before;

  /// The row after the update.
  final T after;

  /// Whether the update changed the value [field] reads from the row.
  ///
  /// The field is named through the model, so a misspelled one does not
  /// compile. Values are compared by content: two lists, maps or models
  /// holding the same values are the same, though they are distinct
  /// objects.
  ///
  /// ```dart
  /// if (change.changed((o) => o.status)) ...
  /// ```
  bool changed(Object? Function(T row) field) =>
      !_same(field(before), field(after));

  /// Whether [a] and [b] hold the same values, compared by content.
  static bool _same(Object? a, Object? b) => switch ((a, b)) {
    (final JsonModel a, final JsonModel b) => _same(a.toJson(), b.toJson()),
    (final List<Object?> a, final List<Object?> b) =>
      a.length == b.length &&
          [
            for (var i = 0; i < a.length; i++) i,
          ].every((i) => _same(a[i], b[i])),
    (final Map<Object?, Object?> a, final Map<Object?, Object?> b) =>
      a.length == b.length &&
          a.keys.every((key) => b.containsKey(key) && _same(a[key], b[key])),
    _ => a == b,
  };
}

/// A row deleted from a table.
final class DeletedRow<T> extends RowChange<T> {
  /// The row [row], deleted by the change numbered [id] at [at].
  const DeletedRow({required super.id, required super.at, required this.row});

  /// The row as it was when it was deleted, read as the model of its table.
  final T row;
}
