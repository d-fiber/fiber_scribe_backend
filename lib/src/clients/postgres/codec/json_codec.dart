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

import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:meta/meta.dart';

/// A value of a `point` column.
///
/// Dart has no type for a point of the plane, and a record `(x, y)` would not
/// say how Postgres writes it. The generated code of a `@GeoPoint` column
/// reads and writes this type, so a model field is typed instead of a string
/// to parse at every use.
///
/// A point holds two doubles, compares by value, and is written `(x,y)` as
/// Postgres writes a `point`. It parses back from that same text:
///
/// ```dart
/// final store = PgPoint(2.35, 48.85);
/// PgPoint.parse('(2.35,48.85)') == store; // true
/// store.toString(); // '(2.35,48.85)'
/// ```
@immutable
final class PgPoint {
  /// The point at [x], [y].
  const PgPoint(this.x, this.y);

  /// The point Postgres writes as `(x,y)`.
  ///
  /// Throws a [FormatException] for any other text.
  factory PgPoint.parse(String text) {
    final match = RegExp(r'^\(([^,]+),([^)]+)\)$').firstMatch(text);
    final x = double.tryParse(match?.group(1) ?? '');
    final y = double.tryParse(match?.group(2) ?? '');
    if (x == null || y == null) throw FormatException('Not a point', text);
    return PgPoint(x, y);
  }

  /// The abscissa.
  final double x;

  /// The ordinate.
  final double y;

  @override
  bool operator ==(Object other) =>
      other is PgPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  /// This point as Postgres writes it.
  @override
  String toString() => '($x,$y)';
}

/// The `double` a `real` or `double precision` column holds, which
/// `to_jsonb` writes as a number, or as the text `NaN`, `Infinity` or
/// `-Infinity`.
double pgDecodeFloat(Object? value) => switch (value) {
  final num number => number.toDouble(),
  'NaN' => double.nan,
  'Infinity' => double.infinity,
  '-Infinity' => double.negativeInfinity,
  _ => throw FormatException('Not a float', value),
};

/// [value] as JSON writes a float column: the text Postgres reads for a
/// value JSON has no number for.
///
/// ```dart
/// pgEncodeFloat(1.5); // 1.5
/// pgEncodeFloat(double.infinity); // 'Infinity'
/// ```
Object pgEncodeFloat(double value) => value.isNaN
    ? 'NaN'
    : value.isInfinite
    ? (value > 0 ? 'Infinity' : '-Infinity')
    : value;

/// The `DateTime` of a `timestamptz` value, in UTC.
DateTime pgDecodeTimestamptz(Object? value) =>
    DateTime.parse(value! as String).toUtc();

/// [value] as a `timestamptz` value, in UTC.
String pgEncodeTimestamptz(DateTime value) => value.toUtc().toIso8601String();

/// The `DateTime` of a `timestamp` value, which has no time zone and is
/// taken as UTC.
DateTime pgDecodeTimestamp(Object? value) =>
    DateTime.parse('${value! as String}Z');

/// [value] as a `timestamp` value, its UTC time without a zone.
String pgEncodeTimestamp(DateTime value) {
  final text = value.toUtc().toIso8601String();
  return text.substring(0, text.length - 1);
}

/// The exact [Decimal] of a `numeric` value, which Postgres sends as text so
/// that no digit is lost.
///
/// Throws a [FormatException] for `NaN`, which a [Decimal] does not hold.
Decimal pgDecodeNumeric(Object? value) => Decimal.parse(value! as String);

/// [value] as a `numeric` value, its digits as written.
String pgEncodeNumeric(Decimal value) => value.toString();

/// The `DateTime` at midnight UTC of a `date` value, `2026-10-01`.
DateTime pgDecodeDate(Object? value) =>
    DateTime.parse('${value! as String}T00:00:00Z');

/// The day of [value] in UTC, as a `date` value.
String pgEncodeDate(DateTime value) =>
    value.toUtc().toIso8601String().substring(0, 10);

/// The `Duration` since midnight of a `time` value, `10:30:00.5`, moved to
/// UTC when it carries an offset, `10:30:00+02`.
Duration pgDecodeTime(Object? value) {
  final text = value! as String;
  final match = RegExp(
    r'^(\d{2}):(\d{2}):(\d{2})(\.\d+)?([+-]\d{2})?(?::?(\d{2}))?$',
  ).firstMatch(text);
  if (match == null) throw FormatException('Not a time', text);
  final fraction = match.group(4);
  var time = Duration(
    hours: int.parse(match.group(1)!),
    minutes: int.parse(match.group(2)!),
    seconds: int.parse(match.group(3)!),
    microseconds: fraction == null
        ? 0
        : (double.parse('0$fraction') * Duration.microsecondsPerSecond).round(),
  );
  if (match.group(5) case final hours?) {
    final sign = hours.startsWith('-') ? -1 : 1;
    time -= Duration(
      hours: int.parse(hours.substring(1)) * sign,
      minutes: int.parse(match.group(6) ?? '0') * sign,
    );
  }
  return time;
}

/// [value], a duration since midnight, as a `time` value, with `+00` when
/// [withTimeZone].
String pgEncodeTime(Duration value, {bool withTimeZone = false}) {
  String two(int number) => number.toString().padLeft(2, '0');
  final micros = value.inMicroseconds % Duration.microsecondsPerSecond;
  final text =
      '${two(value.inHours)}:${two(value.inMinutes % 60)}:'
      '${two(value.inSeconds % 60)}.${micros.toString().padLeft(6, '0')}';
  return withTimeZone ? '$text+00' : text;
}

/// The `Duration` of an `interval` value, as `to_jsonb` writes it,
/// `1 day 02:00:03.5` or `-2 days`, or as [pgEncodeInterval] writes it,
/// `180.0 seconds`.
///
/// Throws a [FormatException] for an interval in months or years, which
/// has no fixed length, and for any text it does not read entirely, rather
/// than answer a duration that leaves part of it out.
Duration pgDecodeInterval(Object? value) {
  final text = value! as String;
  final clock = RegExp(r'^(-?)(\d+):(\d{2}):(\d{2}(?:\.\d+)?)$');
  const units = {
    'day': Duration.microsecondsPerDay,
    'days': Duration.microsecondsPerDay,
    'hour': Duration.microsecondsPerHour,
    'hours': Duration.microsecondsPerHour,
    'minute': Duration.microsecondsPerMinute,
    'minutes': Duration.microsecondsPerMinute,
    'second': Duration.microsecondsPerSecond,
    'seconds': Duration.microsecondsPerSecond,
  };
  final tokens = text.split(' ').where((token) => token.isNotEmpty).toList();
  var micros = 0;
  for (var index = 0; index < tokens.length; index++) {
    final token = tokens[index];
    if (clock.firstMatch(token) case final match?) {
      final part =
          int.parse(match[2]!) * Duration.microsecondsPerHour +
          int.parse(match[3]!) * Duration.microsecondsPerMinute +
          (double.parse(match[4]!) * Duration.microsecondsPerSecond).round();
      micros += match[1] == '-' ? -part : part;
      continue;
    }
    final amount = num.tryParse(token);
    final unit = index + 1 < tokens.length ? tokens[index + 1] : null;
    if (amount == null || unit == null) {
      throw FormatException('Not an interval', text);
    }
    final perUnit = units[unit];
    if (perUnit == null) {
      throw FormatException(
        RegExp(r'^(years?|mons?|months?)$').hasMatch(unit)
            ? 'An interval in months has no fixed length'
            : 'Not an interval',
        text,
      );
    }
    micros += (amount * perUnit).round();
    index++;
  }
  return Duration(microseconds: micros);
}

/// [value] as an `interval` value, in seconds.
///
/// A [Duration] has no days nor months, so the interval is written in
/// seconds alone, which Postgres reads exactly.
///
/// ```dart
/// pgEncodeInterval(const Duration(minutes: 3)); // '180.0 seconds'
/// ```
String pgEncodeInterval(Duration value) =>
    '${value.inMicroseconds / Duration.microsecondsPerSecond} seconds';

/// The bytes of a `bytea` value, which `to_jsonb` writes as `\x` and
/// hexadecimal.
Uint8List pgDecodeBytea(Object? value) {
  final text = value! as String;
  if (!text.startsWith(r'\x') || text.length.isOdd) {
    throw FormatException('Not a bytea', text);
  }
  return Uint8List.fromList([
    for (var index = 2; index < text.length; index += 2)
      int.parse(text.substring(index, index + 2), radix: 16),
  ]);
}

/// [value] as a `bytea` value, `\x` and hexadecimal.
String pgEncodeBytea(Uint8List value) =>
    '\\x${[for (final byte in value) byte.toRadixString(16).padLeft(2, '0')].join()}';
