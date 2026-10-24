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

import 'package:engine/services.dart';

/// A SQLSTATE, the five-character code Postgres gives each error, with
/// the codes scribe reads named.
///
/// A write failure becomes a refusal by its code, and a transaction is
/// tried again by its code; spelling `'23505'` at each place would hide
/// which error it means. The class of a code is its first two
/// characters: every `23` code is an integrity violation.
///
/// ```dart
/// final state = SqlState.of(error);
/// if (state == SqlState.uniqueViolation) print('taken');
/// state?.isIntegrityViolation; // true for any 23 code
/// ```
extension type const SqlState(String code) {
  /// The code of [error].
  SqlState.of(PostgresServerError error) : code = error.code;

  /// A row with the same unique values exists.
  static const SqlState uniqueViolation = SqlState('23505');

  /// A row the write refers to is missing, or still referred to.
  static const SqlState foreignKeyViolation = SqlState('23503');

  /// A required column is null.
  static const SqlState notNullViolation = SqlState('23502');

  /// A check constraint refuses the row.
  static const SqlState checkViolation = SqlState('23514');

  /// A number does not fit its column.
  static const SqlState numericOutOfRange = SqlState('22003');

  /// One statement reached a row twice where it may reach it once, as an
  /// upsert of a list that holds one key twice does.
  static const SqlState cardinalityViolation = SqlState('21000');

  /// Row-level security, or a missing grant, refuses the statement.
  static const SqlState insufficientPrivilege = SqlState('42501');

  /// A serializable transaction met a concurrent one, and may succeed if
  /// tried again.
  static const SqlState serializationFailure = SqlState('40001');

  /// Two transactions waited on each other, and Postgres stopped one.
  static const SqlState deadlockDetected = SqlState('40P01');

  /// A statement ran past the timeout of its query, and Postgres cancelled
  /// it.
  static const SqlState queryCanceled = SqlState('57014');

  /// Whether this code is of class `23`, an integrity constraint violation.
  bool get isIntegrityViolation => code.startsWith('23');

  /// Whether this code is of class `22`, a value Postgres cannot read as
  /// the type it was given for, such as `abc` for an integer.
  bool get isDataException => code.startsWith('22');
}
