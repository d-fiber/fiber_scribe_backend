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

/// A condition every value of a column must meet, written as a `CHECK` by
/// the generator of `scribe_cli`.
///
/// A rule checked only in a route lets through the rows written by a
/// script, a migration or another route that forgot it. As a `CHECK`,
/// Postgres refuses the value whatever writes it, and as a typed value rather
/// than SQL, the generator names the column itself and checks the rule fits
/// its type.
///
/// The generator refuses a condition the type of the column cannot take: a
/// bound on a column that is not an integer, a float or a `numeric`, a text
/// rule on a column that holds no free text or on an array, bounds or
/// lengths that cross, a pattern that is not a regular expression, an empty
/// [Check.oneOf]. A typed rule is also checked in Dart before the write is
/// sent, by the draft and the setters of the update, so that a value it
/// refuses is an `invalid` failure naming the field; a bound on a `numeric`
/// and a [Check.sql] are checked by Postgres alone, whose refusal is a
/// `conflict` failure without a field. A text column holding a Dart enum
/// gets its own `IN` condition without one.
///
/// A column takes it as `check`:
///
/// ```dart
/// ..integer('totalCents', check: Check.atLeast(0))
/// ..text('provider', check: Check.oneOf(['password', 'google', 'apple']))
/// ..text('title', check: Check.notBlank)
/// ```
@immutable
final class Check {
  /// A number of at least [min].
  const Check.atLeast(num min) : this._(min: min);

  /// A number of at most [max].
  const Check.atMost(num max) : this._(max: max);

  /// A number from [min] to [max], both included.
  const Check.between(num min, num max) : this._(min: min, max: max);

  /// A text that is one of [values].
  const Check.oneOf(List<String> values) : this._(values: values);

  /// A text of [min] to [max] characters, both included.
  const Check.length(int min, int max) : this._(minLength: min, maxLength: max);

  /// A text that matches the regular expression [pattern], as Postgres
  /// reads it with `~`: anchor it with `^` and `$` to match the whole text.
  const Check.matches(String pattern) : this._(pattern: pattern);

  /// A condition written in SQL over the columns of the row, which nothing
  /// checks: the last resort when no other form says it.
  const Check.sql(String sql) : this._(sql: sql);

  /// A condition of the bounds, the texts or the SQL given, each null when
  /// the form does not use it.
  const Check._({
    this.min,
    this.max,
    this.values,
    this.refusesBlank = false,
    this.minLength,
    this.maxLength,
    this.pattern,
    this.sql,
  });

  /// A text that holds something other than spaces.
  static const Check notBlank = Check._(refusesBlank: true);

  /// The least number allowed, or null.
  final num? min;

  /// The greatest number allowed, or null.
  final num? max;

  /// The texts allowed, or null.
  final List<String>? values;

  /// Whether a text of spaces only is refused.
  final bool refusesBlank;

  /// The fewest characters a text holds, or null.
  final int? minLength;

  /// The most characters a text holds, or null.
  final int? maxLength;

  /// The regular expression a text matches, or null.
  final String? pattern;

  /// The SQL of a [Check.sql], or null.
  final String? sql;
}
