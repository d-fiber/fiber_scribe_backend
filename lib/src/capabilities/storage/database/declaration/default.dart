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

/// The value Postgres gives a column that an insert leaves out.
///
/// A creation time or a random key given by the code depends on every
/// writer remembering it, a script or another client included, and the time
/// then comes from the clock of whichever machine wrote. A default lives in
/// the table, so every insert gets it, and the draft of the model may leave
/// the field null.
///
/// The generator of `scribe_cli` writes the SQL and checks the default against
/// the column: [now] only on a date, a time or a timestamp, [uuid] only on a
/// `uuid`, and a value only of the Dart type of the field, so that
/// `Default.now` on a text or `'0'` on an integer does not generate.
/// [Default.sql] says what the others cannot, unchecked. A draft that leaves
/// the field null leaves the column out of the insert, so the default
/// applies.
///
/// A column takes it as `defaultsTo`, where a plain value, a number, a
/// boolean, a string or a Dart enum value, stands for [Default.value]:
///
/// ```dart
/// ..timestamptz('createdAt', defaultsTo: Default.now)
/// ..integer('attempts', defaultsTo: 0)
/// ..jsonb('settings', defaultsTo: Default.sql("'{}'::jsonb"))
/// ```
@immutable
final class Default {
  /// A default written in SQL, such as `'{}'::jsonb`, which nothing checks:
  /// the last resort when no other form says it.
  const Default.sql(String this.sql) : value = null, function = null;

  /// A default that is the constant [value]: a number, a boolean, a string
  /// or a Dart enum value, written as a SQL literal.
  const Default.value(Object this.value) : sql = null, function = null;

  /// A default that is the function [function] of Postgres, [now] or [uuid].
  const Default._(String this.function) : sql = null, value = null;

  /// The time of the insert, `now()`.
  static const Default now = Default._('now');

  /// A UUID version 7, `scribe_uuidv7()`, ordered by the time of the insert
  /// as the identifiers of `Identifier.next()` are.
  ///
  /// The function comes with the migrations of scribe, applied before those
  /// of the project. A table created with `gen_random_uuid()`, a version 4,
  /// still passes the schema check, with a warning that gives the
  /// `ALTER TABLE` that moves it to `scribe_uuidv7()`.
  static const Default uuid = Default._('uuid');

  /// The SQL of a [Default.sql], or null.
  final String? sql;

  /// The constant of a [Default.value], or null.
  final Object? value;

  /// `now` or `uuid` for [now] and [uuid], or null.
  final String? function;
}
