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

import 'dart:async';

import 'package:scribe/src/types/errors/refusal.dart';

/// The outcome of a database write: what it wrote, or why it was refused.
///
/// A write fails for reasons a caller must handle, a duplicate key or a
/// value out of its column's range, and a thrown driver error would let a
/// route forget them. A write returns this instead, a [Written] with the
/// rows or a [Rejected] with the [Refusal] the client should read. It is
/// apart from the `Result` a route returns, so a route says what it sends
/// back: often the [Written] value with `Ok`, and the [Refusal] with
/// `Failure`.
///
/// ```dart
/// switch (await orderTable.insert(draft)) {
///   case Written(:final value):
///     return Ok(value, status: 201);
///   case Rejected(:final refusal):
///     return Failure(refusal);
/// }
/// ```
sealed class WriteResult<T> {
  /// An outcome, built as a [Written] or a [Rejected].
  const WriteResult();

  /// Whether the write happened.
  bool get isWritten => this is Written<T>;

  /// This outcome with its value passed through [convert], or the same
  /// refusal.
  ///
  /// ```dart
  /// final names = (await orderTable.insertAll(drafts)).map(
  ///   (orders) => [for (final order in orders) order.name],
  /// );
  /// ```
  WriteResult<R> map<R>(R Function(T value) convert);

  /// The outcome of [next] run on the value, or the same refusal without
  /// running it, so that a write that depends on another stops at the
  /// first refusal.
  ///
  /// ```dart
  /// final shipped = await (await orderTable.insert(draft)).then(
  ///   (order) => shipmentTable.insert(ShipmentDraft(order: order.id)),
  /// );
  /// ```
  Future<WriteResult<R>> then<R>(
    FutureOr<WriteResult<R>> Function(T value) next,
  );
}

/// A write that happened, with what it produced.
final class Written<T> extends WriteResult<T> {
  /// An outcome carrying [value].
  const Written(this.value);

  /// What the write produced, such as the row read back.
  final T value;

  @override
  Written<R> map<R>(R Function(T value) convert) => Written(convert(value));

  @override
  Future<WriteResult<R>> then<R>(
    FutureOr<WriteResult<R>> Function(T value) next,
  ) async => next(value);
}

/// A write that was refused, with the reason.
final class Rejected<T> extends WriteResult<T> {
  /// An outcome carrying [refusal].
  const Rejected(this.refusal);

  /// Why the write did not happen, as the client reads it.
  final Refusal refusal;

  @override
  Rejected<R> map<R>(R Function(T value) convert) => Rejected(refusal);

  @override
  Future<WriteResult<R>> then<R>(
    FutureOr<WriteResult<R>> Function(T value) next,
  ) async => Rejected(refusal);
}
