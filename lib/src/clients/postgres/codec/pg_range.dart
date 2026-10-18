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
import 'package:scribe/src/clients/postgres/codec/json_codec.dart';

/// A value of a range column: the values from [lower] to [upper].
///
/// A booking from 9 to 11, or a price valid between two dates, is one value
/// in Postgres, which an exclusion rule keeps from overlapping another. Two
/// columns would lose that rule, and a text `[1,10)` would be parsed by hand
/// at every use, so the generated code of a range column reads and writes
/// this type.
///
/// A range holds two bounds, either of which may be null for an open side,
/// and whether each is included, or it is the empty range, and two ranges
/// compare by value. Postgres stores a range of integers or of days in its
/// canonical form, lower bound included and upper bound excluded:
/// `PgRange(1, 10, upperInclusive: true)` is read back as `PgRange(1, 11)`.
/// A bound at `infinity` is not read, since no Dart value holds it: a null
/// bound says the same.
///
/// A bounded, an open-ended and an empty range are written this way:
///
/// ```dart
/// const PgRange(1, 10); // [1,10)
/// PgRange(DateTime.utc(2026, 10, 1), null); // from that day, without end
/// const PgRange<int>.empty(); // empty
/// ```
@immutable
final class PgRange<T extends Object> {
  /// The values from [lower] to [upper], a null bound leaving that side
  /// open; [lower] included and [upper] excluded unless said otherwise.
  ///
  /// An open side is never inclusive, as Postgres writes it, so that a
  /// range read back equals the one written.
  const PgRange(
    this.lower,
    this.upper, {
    bool lowerInclusive = true,
    bool upperInclusive = false,
  }) : lowerInclusive = lower != null && lowerInclusive,
       upperInclusive = upper != null && upperInclusive,
       isEmpty = false;

  /// The range that holds no value.
  const PgRange.empty()
    : lower = null,
      upper = null,
      lowerInclusive = false,
      upperInclusive = false,
      isEmpty = true;

  /// The lower bound, or null when the range has none.
  final T? lower;

  /// The upper bound, or null when the range has none.
  final T? upper;

  /// Whether [lower] belongs to the range.
  final bool lowerInclusive;

  /// Whether [upper] belongs to the range.
  final bool upperInclusive;

  /// Whether the range holds no value.
  final bool isEmpty;

  @override
  bool operator ==(Object other) =>
      other is PgRange<T> &&
      other.isEmpty == isEmpty &&
      other.lower == lower &&
      other.upper == upper &&
      other.lowerInclusive == lowerInclusive &&
      other.upperInclusive == upperInclusive;

  @override
  int get hashCode =>
      Object.hash(isEmpty, lower, upper, lowerInclusive, upperInclusive);

  @override
  String toString() => isEmpty
      ? 'empty'
      : '${lowerInclusive ? '[' : '('}${lower ?? ''},'
            '${upper ?? ''}${upperInclusive ? ']' : ')'}';
}

/// The range of integers of an `int4range` or `int8range` value.
PgRange<int> pgDecodeIntRange(Object? value) => _decode(value, int.parse);

/// [value] as an `int4range` or `int8range` value.
String pgEncodeIntRange(PgRange<int> value) =>
    _encode(value, (bound) => '$bound');

/// The range of a `numrange` value, its bounds exact decimals.
PgRange<Decimal> pgDecodeNumericRange(Object? value) =>
    _decode(value, Decimal.parse);

/// [value] as a `numrange` value.
String pgEncodeNumericRange(PgRange<Decimal> value) =>
    _encode(value, (bound) => bound.toString());

/// The range of days of a `daterange` value, each at midnight UTC.
PgRange<DateTime> pgDecodeDateRange(Object? value) =>
    _decode(value, pgDecodeDate);

/// [value] as a `daterange` value.
String pgEncodeDateRange(PgRange<DateTime> value) =>
    _encode(value, pgEncodeDate);

/// The range of a `tsrange` value, its times taken as UTC.
PgRange<DateTime> pgDecodeTimestampRange(Object? value) =>
    _decode(value, pgDecodeTimestamp);

/// [value] as a `tsrange` value.
String pgEncodeTimestampRange(PgRange<DateTime> value) =>
    _encode(value, pgEncodeTimestamp);

/// The range of a `tstzrange` value, in UTC whatever the time zone of the
/// session that wrote it.
PgRange<DateTime> pgDecodeTimestamptzRange(Object? value) =>
    _decode(value, pgDecodeTimestamptz);

/// [value] as a `tstzrange` value.
String pgEncodeTimestamptzRange(PgRange<DateTime> value) =>
    _encode(value, pgEncodeTimestamptz);

/// A range as Postgres writes it: `[` or `(`, a lower bound, a comma, an
/// upper bound, `]` or `)`; each bound empty, bare, or in double quotes with
/// `\"` inside.
final RegExp _range = RegExp(
  r'^([\[(])("(?:[^"\\]|\\.)*"|[^,]*),("(?:[^"\\]|\\.)*"|[^\])]*)([\])])$',
);

/// The range Postgres writes as [value], `[1,10)`, `(,"2026-10-01 09:00:00")`
/// or `empty`, each bound read by [bound].
///
/// Throws a [FormatException] for any other text, and for a bound at
/// `infinity`.
PgRange<T> _decode<T extends Object>(
  Object? value,
  T Function(String bound) bound,
) {
  final text = value! as String;
  if (text == 'empty') return PgRange<T>.empty();
  final match = _range.firstMatch(text);
  if (match == null) throw FormatException('Not a range', text);
  T? read(String raw) {
    if (raw.isEmpty) return null;
    final unquoted = raw.startsWith('"')
        ? raw.substring(1, raw.length - 1).replaceAll(r'\"', '"')
        : raw;
    if (unquoted.endsWith('infinity')) {
      throw FormatException('A range bound at infinity is not read', text);
    }
    return bound(unquoted);
  }

  return PgRange<T>(
    read(match[2]!),
    read(match[3]!),
    lowerInclusive: match[1] == '[',
    upperInclusive: match[4] == ']',
  );
}

/// [value] as the text Postgres reads for a range, each bound written by
/// [bound] and quoted.
String _encode<T extends Object>(
  PgRange<T> value,
  String Function(T bound) bound,
) {
  if (value.isEmpty) return 'empty';
  String write(T? raw) => raw == null ? '' : '"${bound(raw)}"';
  return '${value.lowerInclusive ? '[' : '('}${write(value.lower)},'
      '${write(value.upper)}${value.upperInclusive ? ']' : ')'}';
}
