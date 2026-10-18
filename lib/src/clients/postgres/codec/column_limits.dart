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

import 'package:decimal/decimal.dart';
import 'package:meta/meta.dart';

/// A value that its column cannot hold, found before the write is sent.
///
/// The generated writers throw it, and a table answers it as an `invalid`
/// refusal that names [field], instead of the error Postgres would give,
/// which names a column the client does not know and, for a `numeric` with
/// too many decimals, does not come at all: Postgres rounds.
@internal
final class ColumnValueError implements Exception {
  /// An error on [field], which [message] explains.
  const ColumnValueError(this.field, this.message);

  /// The Dart name of the field whose value does not fit.
  final String field;

  /// The reason the value does not fit, in words a client can read, such
  /// as `holds at most 20 characters, not 24`.
  final String message;

  @override
  String toString() => 'ColumnValueError: $field $message';
}

/// [value], a text of at most [length] characters, for a `varchar` or a
/// `char` column.
///
/// Throws a [ColumnValueError] on [field] past [length], counted in
/// characters as Postgres counts them, not in UTF-16 units.
///
/// ```dart
/// pgLimitLength('𝔸𝔹', 2, 'code'); // '𝔸𝔹', two characters in four UTF-16 units
/// pgLimitLength('𝔸𝔹𝔸', 2, 'code'); // throws
/// ```
T pgLimitLength<T extends String>(T value, int length, String field) {
  final characters = value.runes.length;
  if (characters > length) {
    throw ColumnValueError(
      field,
      'holds at most $length characters, not $characters',
    );
  }
  return value;
}

/// [value], a number of at most [precision] digits with at most [scale]
/// after the point, for a `numeric(precision, scale)` column.
///
/// Throws a [ColumnValueError] on [field] for a text that is not a number,
/// for too many digits before the point, which Postgres refuses, and for
/// too many after it, which Postgres would round without a word.
T pgLimitNumeric<T extends String>(
  T value,
  int precision,
  int scale,
  String field,
) {
  final match = RegExp(r'^[+-]?(\d*)(?:\.(\d*))?$').firstMatch(value);
  final whole = match?.group(1) ?? '';
  final fraction = match?.group(2) ?? '';
  if (match == null || whole.isEmpty && fraction.isEmpty) {
    if (value == 'NaN') return value;
    throw ColumnValueError(field, 'is not a number');
  }
  final digits = whole.replaceFirst(RegExp('^0+'), '').length;
  if (digits > precision - scale) {
    throw ColumnValueError(
      field,
      'holds at most ${precision - scale} digits before the point',
    );
  }
  if (fraction.length > scale) {
    throw ColumnValueError(
      field,
      'holds at most $scale digits after the point',
    );
  }
  return value;
}

/// [value], for a `numeric` column of [precision] digits, [scale] of them
/// after the point, checked as [pgLimitNumeric] checks its text.
///
/// Throws a [ColumnValueError] naming [field] for a value it cannot hold.
Decimal pgLimitDecimal(
  Decimal value,
  int precision,
  int scale,
  String field,
) {
  pgLimitNumeric(value.toString(), precision, scale, field);
  return value;
}

/// [value], a string of `0` and `1`, for a `bit` column of exactly
/// [length] bits when [exact], or a `bit varying` column of at most
/// [length] bits, any length when null.
///
/// Throws a [ColumnValueError] on [field] otherwise.
T pgLimitBits<T extends String>(
  T value,
  int? length,
  String field, {
  bool exact = false,
}) {
  if (!RegExp(r'^[01]*$').hasMatch(value)) {
    throw ColumnValueError(field, 'holds only the digits 0 and 1');
  }
  if (length != null &&
      (exact ? value.length != length : value.length > length)) {
    throw ColumnValueError(
      field,
      exact ? 'holds exactly $length bits' : 'holds at most $length bits',
    );
  }
  return value;
}

/// [value], an integer that fits in [bits] bits, for a `smallint` (16) or
/// an `integer` (32) column.
///
/// Throws a [ColumnValueError] on [field] otherwise.
T pgLimitInt<T extends int>(T value, int bits, String field) {
  final max = (1 << (bits - 1)) - 1;
  if (value > max || value < -max - 1) {
    throw ColumnValueError(field, 'holds a number from ${-max - 1} to $max');
  }
  return value;
}

/// [value], checked against the bounds [min] and [max] of the `Check` of
/// its column before it is sent.
///
/// Throws a [ColumnValueError] naming [field] for a value out of bounds.
T pgCheckRange<T extends num>(T value, num? min, num? max, String field) {
  if (min != null && value < min) {
    throw ColumnValueError(field, 'is at least $min');
  }
  if (max != null && value > max) {
    throw ColumnValueError(field, 'is at most $max');
  }
  return value;
}

/// [value], checked to be one of [values], the check `oneOf` of its
/// column.
///
/// Throws a [ColumnValueError] naming [field] for another value.
T pgCheckOneOf<T extends String>(T value, List<String> values, String field) {
  if (!values.contains(value)) {
    throw ColumnValueError(field, 'is one of ${values.join(', ')}');
  }
  return value;
}

/// [value], checked to hold something other than spaces, the
/// check `notBlank` of its column.
///
/// Throws a [ColumnValueError] naming [field] for a blank text.
T pgCheckNotBlank<T extends String>(T value, String field) {
  if (value.trim().isEmpty) {
    throw ColumnValueError(field, 'is not blank');
  }
  return value;
}

/// [value], checked to hold from [min] to [max] characters, the
/// check `length` of its column, counted as Postgres counts them.
///
/// Throws a [ColumnValueError] naming [field] for a text out of bounds.
T pgCheckLength<T extends String>(T value, int min, int max, String field) {
  final length = value.runes.length;
  if (length < min || length > max) {
    throw ColumnValueError(field, 'holds $min to $max characters');
  }
  return value;
}

/// [value], checked to match [pattern], the check `matches` of its
/// column; Postgres checks it again with its own reading of the pattern.
///
/// Throws a [ColumnValueError] naming [field] for a text that does not
/// match.
T pgCheckMatches<T extends String>(T value, String pattern, String field) {
  if (!RegExp(pattern).hasMatch(value)) {
    throw ColumnValueError(field, 'matches $pattern');
  }
  return value;
}
