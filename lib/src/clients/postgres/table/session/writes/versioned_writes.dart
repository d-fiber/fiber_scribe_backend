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

/// The writes of a [TableSession] that check the version of the row, on a
/// table with a version column.
///
/// Two callers that read the same row and both write it back would each
/// erase what the other wrote. These writes name the version the caller
/// read, so the second one finds no row and is answered a `conflict`
/// failure; the generated `updateIfUnchanged` and `deleteIfUnchanged` of a
/// table call them with the version of the row they are given.
base mixin _VersionedWrites<
  T extends JsonModel,
  K extends Object,
  W extends Where<W>,
  U extends Updates<U>,
  D extends Object
>
    on _TableAccess<T, K, W, U, D> {
  /// Sets the values [values] writes on the row of key [key], when its
  /// version still is [version], and answers the row as stored.
  ///
  /// A row changed or deleted since it was read is a `conflict` failure:
  /// the write would erase what another wrote in between.
  @internal
  Future<WriteResult<T>> updateIfUnchanged(
    K key,
    int version,
    U Function(U o) values,
  ) async {
    final result = await _unchanged(key, version).updateReturning(values);
    return switch (result) {
      Written(value: [final row]) => Written(row),
      Written() => const Rejected(_changed),
      Rejected(:final refusal) => Rejected(refusal),
    };
  }

  /// Deletes the row of key [key], when its version still is [version].
  ///
  /// A row changed or deleted since it was read is a `conflict` failure.
  @internal
  Future<WriteResult<void>> deleteIfUnchanged(K key, int version) async {
    final result = await _unchanged(key, version).delete();
    return switch (result) {
      Written(value: 1) => const Written(null),
      Written() => const Rejected(_changed),
      Rejected(:final refusal) => Rejected(refusal),
    };
  }

  /// The row of key [key] the caller reaches, when its version column
  /// still holds [version].
  ///
  /// Throws a [TypeError] on a table without a version column, which the
  /// generated code never calls these writes on.
  FilteredQuery<T, W, U> _unchanged(K key, int version) => all
      .whereKeyAndVersion(table.keyValues(key), table.schema.version!, version);
}

/// The refusal of a write that checks a version, when the row changed or
/// was deleted since it was read.
const Refusal _changed = Refusal.conflict(
  'the row changed or was deleted since it was read',
);
