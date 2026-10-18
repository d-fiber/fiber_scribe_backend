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

/// How the JSON rows of a table of [C] become entries [E].
///
/// The cases are the row alone, [_Rows], and the row with one, two or three
/// relations, [_With1] to [_With3]: the entries a query or a relation
/// answers are positional records whose length is the case. Each case
/// answers one entry per row, in the order of the rows.
sealed class _Shape<C extends JsonModel, E> {
  /// A way to turn rows into entries.
  const _Shape();

  /// The entries of [rows], JSON rows of [table], in their order, each
  /// relation read past the owner filter with [system] when given.
  Future<List<E>> build(
    TableClient<C, dynamic, dynamic, dynamic, dynamic> table,
    List<Map<String, Object?>> rows,
    System? system,
  );
}

/// The shape of a row with one relation, which an `and` grows by a second.
///
/// Its entries are `(row, loaded)`, a shape only `include` builds, as a
/// [_With1]; the type of the entries cannot say which case it is, so the
/// cast lives here once rather than at each `and`.
extension _OneRelation<C extends JsonModel, X> on _Shape<C, (C, X)> {
  /// This shape with [second] loaded for each row as well.
  _With2<C, X, Y> withSecond<Y>(RelationLink<dynamic, C, Y> second) =>
      _With2((this as _With1<C, X>).first, second);
}

/// The shape of a row with two relations, which an `and` grows by a third.
///
/// Its entries are `(row, first, second)`, a shape only [_OneRelation]
/// builds, as a [_With2]; the cast lives here once rather than at each
/// `and`.
extension _TwoRelations<C extends JsonModel, X, Y> on _Shape<C, (C, X, Y)> {
  /// This shape with [third] loaded for each row as well.
  _With3<C, X, Y, Z> withThird<Z>(RelationLink<dynamic, C, Z> third) {
    final shape = this as _With2<C, X, Y>;
    return _With3(shape.first, shape.second, third);
  }
}

/// Each row as its model.
final class _Rows<C extends JsonModel> extends _Shape<C, C> {
  /// The shape that reads each row as its model.
  const _Rows();

  @override
  Future<List<C>> build(
    TableClient<C, dynamic, dynamic, dynamic, dynamic> table,
    List<Map<String, Object?>> rows,
    System? system,
  ) async => [for (final row in rows) table.read(row)];
}

/// Each row with what one relation loads for it.
final class _With1<C extends JsonModel, X> extends _Shape<C, (C, X)> {
  /// Each row with what [first] loads for it.
  const _With1(this.first);

  /// The relation loaded.
  final RelationLink<dynamic, C, X> first;

  @override
  Future<List<(C, X)>> build(
    TableClient<C, dynamic, dynamic, dynamic, dynamic> table,
    List<Map<String, Object?>> rows,
    System? system,
  ) async {
    final x = await first._loadFor(rows, system);
    return [for (final (i, row) in rows.indexed) (table.read(row), x[i])];
  }
}

/// Each row with what two relations load for it.
final class _With2<C extends JsonModel, X, Y> extends _Shape<C, (C, X, Y)> {
  /// Each row with what [first] and [second] load for it.
  const _With2(this.first, this.second);

  /// The first relation loaded.
  final RelationLink<dynamic, C, X> first;

  /// The second relation loaded.
  final RelationLink<dynamic, C, Y> second;

  @override
  Future<List<(C, X, Y)>> build(
    TableClient<C, dynamic, dynamic, dynamic, dynamic> table,
    List<Map<String, Object?>> rows,
    System? system,
  ) async {
    final x = await first._loadFor(rows, system);
    final y = await second._loadFor(rows, system);
    return [
      for (final (i, row) in rows.indexed) (table.read(row), x[i], y[i]),
    ];
  }
}

/// Each row with what three relations load for it.
final class _With3<C extends JsonModel, X, Y, Z>
    extends _Shape<C, (C, X, Y, Z)> {
  /// Each row with what [first], [second] and [third] load for it.
  const _With3(this.first, this.second, this.third);

  /// The first relation loaded.
  final RelationLink<dynamic, C, X> first;

  /// The second relation loaded.
  final RelationLink<dynamic, C, Y> second;

  /// The third relation loaded.
  final RelationLink<dynamic, C, Z> third;

  @override
  Future<List<(C, X, Y, Z)>> build(
    TableClient<C, dynamic, dynamic, dynamic, dynamic> table,
    List<Map<String, Object?>> rows,
    System? system,
  ) async {
    final x = await first._loadFor(rows, system);
    final y = await second._loadFor(rows, system);
    final z = await third._loadFor(rows, system);
    return [
      for (final (i, row) in rows.indexed) (table.read(row), x[i], y[i], z[i]),
    ];
  }
}
