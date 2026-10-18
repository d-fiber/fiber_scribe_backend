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

part of 'query.dart';

/// Where the values a [Selection] reads come from, in one run of the
/// function given to `select`.
///
/// The function runs first to record what it asks, with no value to read
/// yet, then once per row or group read. Each run reads through one of
/// three sources: [_Recording], [_FromRow] and [_FromAggregates], so the
/// selection itself never checks which run it is in.
sealed class _SelectionSource {
  /// The base of the three sources, which carries nothing.
  const _SelectionSource();

  /// The values of the keys of the group read, by label, or null outside a
  /// group.
  Map<String, Object?>? get groupKeys;

  /// The value of the column [name] as Postgres sent it.
  ///
  /// Throws a [StateError] when this source has no single value of it, and
  /// a [_ReadsRows] while recording a select that is not grouped.
  Object? valueOf(String name);

  /// The [index]th aggregate a run asks for, [aggregate], read by [decode],
  /// or [placeholder] while recording.
  ///
  /// Throws a [StateError] when this source has no such aggregate.
  A aggregate<A>(
    int index,
    _Aggregate aggregate,
    A Function(Object? value) decode,
    A placeholder,
  );
}

/// The source of the first run, which records what the function asks
/// before any statement is sent.
///
/// A grouped select has already read the keys of a first group, [groupKeys],
/// so that the run can read them. A select that is not grouped has none,
/// and a value asked for stops the run with a [_ReadsRows]: the select then
/// reads one entry per row.
final class _Recording extends _SelectionSource {
  /// The recording run, with the keys of a first group when grouped.
  const _Recording([this.groupKeys]);

  @override
  final Map<String, Object?>? groupKeys;

  @override
  Object? valueOf(String name) => switch (groupKeys) {
    final keys? => _keyOf(keys, name),
    null => throw const _ReadsRows(),
  };

  @override
  A aggregate<A>(
    int index,
    _Aggregate aggregate,
    A Function(Object? value) decode,
    A placeholder,
  ) => placeholder;
}

/// The source of a run over one row of a select that reads values per
/// row.
final class _FromRow extends _SelectionSource {
  /// The run over [row], the JSON of the row by column name.
  const _FromRow(this.row);

  /// The row the values are read from, by column name.
  final Map<String, Object?> row;

  @override
  Map<String, Object?>? get groupKeys => null;

  @override
  Object? valueOf(String name) => row[name];

  @override
  A aggregate<A>(
    int index,
    _Aggregate aggregate,
    A Function(Object? value) decode,
    A placeholder,
  ) => throw StateError(
    'A select that reads values per row cannot read the '
    '${aggregate.label} of all of them: read it in another select, or '
    'groupBy a column.',
  );
}

/// The source of a run over the aggregates read: those of one group, or
/// those of every row of a select that is not grouped.
final class _FromAggregates extends _SelectionSource {
  /// The run over [values], the aggregates [recorded] asked for read in
  /// the same order, with the [groupKeys] of the group when grouped.
  const _FromAggregates(this.values, this.recorded, [this.groupKeys]);

  /// The values of the aggregates, in the order they were recorded.
  final List<Object?> values;

  /// What the recording run asked for, which each later run must ask in
  /// the same order.
  final List<_Aggregate> recorded;

  @override
  final Map<String, Object?>? groupKeys;

  @override
  Object? valueOf(String name) => switch (groupKeys) {
    final keys? => _keyOf(keys, name),
    null => throw StateError(
      'A select asked for the value of $name on one row and not on the '
      'others: it must ask for the same values every time.',
    ),
  };

  @override
  A aggregate<A>(
    int index,
    _Aggregate aggregate,
    A Function(Object? value) decode,
    A placeholder,
  ) {
    if (index >= values.length ||
        recorded[index].expression != aggregate.expression) {
      throw StateError(
        'A select asked for the ${aggregate.label} on one row and not on '
        'the others: it must ask for the same values every time.',
      );
    }
    return decode(values[index]);
  }
}

/// The value of the key [name] of a group, from its [keys].
///
/// Throws a [StateError] when the groups are not made by [name], which has
/// then no single value per group.
Object? _keyOf(Map<String, Object?> keys, String name) {
  if (keys.containsKey(name)) return keys[name];
  throw StateError(
    'A group has no single value of $name: add '
    'groupBy((o) => o.$name), or read an aggregate of it.',
  );
}

/// Raised while recording, by a selection that reads a value per row.
///
/// The recording run has no row to read a value from, and no value of the
/// type the column decodes to stands in for one; this exception stops the
/// run, and tells `select` to read one entry per row instead of the
/// aggregates of all of them. It never leaves `select`.
final class _ReadsRows implements Exception {
  /// The signal that the function reads values per row.
  const _ReadsRows();
}
