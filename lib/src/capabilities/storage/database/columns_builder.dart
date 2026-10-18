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

import 'package:scribe/src/capabilities/storage/database/declaration/access.dart';
import 'package:scribe/src/capabilities/storage/database/declaration/check.dart';
import 'package:scribe/src/capabilities/storage/database/declaration/reference.dart';
import 'package:scribe/src/clients/postgres/schema/generated.dart';
import 'package:scribe/src/clients/postgres/schema/identity.dart';

/// The columns of a `DatabaseClientBuilder`, one method per Postgres type.
///
/// A column type written as free SQL text is checked by nobody until
/// Postgres reads it, and the Dart type of its field can disagree with it
/// without a word. Each method names one Postgres type, so the generator of
/// `scribe_cli` knows the Dart type of the field, and the options a type
/// cannot take are absent from its method: only `text` is encrypted, only an
/// integer has an identity.
///
/// A column is named by its field, in camel case, and stored in snake case
/// (`createdAt` is `created_at`), or as `columnName` says. The options every
/// method takes:
///
/// | Option | What it declares |
/// | --- | --- |
/// | `primary` | the key, or one column of it; its field gets a type of its own, `TodoId` for the single key of `todos`, `ItemRegion` for the column `region` of a key of several |
/// | `nullable` | a column that accepts null, whose field is nullable |
/// | `unique`, `index` | a unique index, or an index the column leads |
/// | `array` | a list of values of the type, `text[]`, whose field is a `List` |
/// | `defaultsTo` | a `Default`, or a plain value, which a draft may then leave out |
/// | `check` | a `Check` every value meets |
/// | `references` | a `Ref` to the table of another function; the field takes the type of its key |
/// | `owner` | the account a row belongs to, which filters every query; it references the accounts |
/// | `members` | the group a row is shared with, through `Members` |
/// | `secret` | written to the database but never into `toJson`; the field is nullable, and `nullable` says whether the column is |
/// | `readableBy` | the callers besides the owner who read the column, a `Grantee` |
/// | `generated` | computed by Postgres from the row, through `Generated` |
/// | `columnName` | the name of the column in place of the field in snake case |
///
/// Each method takes a type argument `T` when the field is not of the
/// default type of its column: an extension type over it, such as
/// `ObjectKey`, a Dart enum held in a `text` column, a model held in a
/// `jsonb` one, the model of a composite type. A type the generator writes
/// itself, the key of another table or a composite model, is named by its
/// generated name. The generator refuses a type the column cannot hold.
///
/// ```dart
/// ..columns((c) => c
///   ..uuid('id', primary: true, defaultsTo: Default.uuid)
///   ..text<OrderStatus>('status', defaultsTo: OrderStatus.draft)
///   ..numeric('price', precision: 12, scale: 2)
///   ..text('tags', array: true)
///   ..timestamptz('deletedAt', nullable: true, deletedAt: true))
/// ```
final class ColumnsBuilder {
  /// A builder, which the declaration of the columns receives.
  ColumnsBuilder();

  /// Declares a `uuid` column, a `String`.
  ///
  /// The key of a table gets a type of its own, such as `TodoId`, and a
  /// column that references a table the type of its key.
  void uuid<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `text` column, a `String`, or a Dart enum written by its name
  /// when [T] is one.
  ///
  /// Only this column is [encrypted], with the keys of
  /// `DATABASE_ENCRYPTION_KEYS`, and [searchable] by equality through a
  /// blind index; [collation] names its collation, such as `C`.
  void text<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    String? collation,
    bool encrypted = false,
    bool searchable = false,
  }) {}

  /// Declares a `varchar(length)` column, a `String` of at most [length]
  /// characters, checked before the write is sent.
  void varchar<T extends Object?>(
    String field,
    int length, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    String? collation,
  }) {}

  /// Declares a `char(length)` column, a `String` padded with spaces to
  /// [length] characters.
  void char<T extends Object?>(
    String field,
    int length, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    String? collation,
  }) {}

  /// Declares a `boolean` column, a `bool`.
  void boolean<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `smallint` column, an `int` from -32768 to 32767.
  ///
  /// With [identity], the database numbers it; with [version], it counts
  /// the writes of its row, for `updateIfUnchanged`.
  void smallint<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    Identity? identity,
    bool version = false,
  }) {}

  /// Declares an `integer` column, an `int` of 32 bits.
  ///
  /// With [identity], the database numbers it; with [version], it counts
  /// the writes of its row, for `updateIfUnchanged`.
  void integer<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    Identity? identity,
    bool version = false,
  }) {}

  /// Declares a `bigint` column, an `int` of 64 bits.
  ///
  /// With [identity], the database numbers it; with [version], it counts
  /// the writes of its row, for `updateIfUnchanged`.
  void bigint<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    Identity? identity,
    bool version = false,
  }) {}

  /// Declares a `smallserial` column, an `int` the database numbers, which
  /// no draft writes.
  void smallserial<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `serial` column, an `int` the database numbers, which no
  /// draft writes.
  void serial<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `bigserial` column, an `int` the database numbers, which no
  /// draft writes.
  void bigserial<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `real` column, a four-byte `double`.
  void real<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `double precision` column, a `double`.
  void doublePrecision<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `numeric(precision, scale)` column, a `Decimal`, which keeps
  /// every digit; a value with more digits than [precision] and [scale]
  /// allow is refused before the write is sent.
  void numeric<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    int? precision,
    int? scale,
  }) {}

  /// Declares a `date` column, a `DateTime` at midnight UTC.
  void date<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `time` column, a time of day as the `Duration` since midnight,
  /// of [precision] fractional digits when given, keeping its offset when
  /// [withTimeZone].
  void time<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    int? precision,
    bool withTimeZone = false,
  }) {}

  /// Declares a `timestamptz` column, a `DateTime` in UTC, of [precision]
  /// fractional digits when given.
  ///
  /// With [changedAt], the database sets it to the time of each write of
  /// its row; with [deletedAt], it marks the row deleted, a `delete` setting
  /// it rather than removing the row.
  void timestamptz<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    int? precision,
    bool changedAt = false,
    bool deletedAt = false,
  }) {}

  /// Declares a `timestamp` column, a `DateTime` without a time zone, of
  /// [precision] fractional digits when given.
  ///
  /// With [changedAt], the database sets it to the time of each write of
  /// its row; with [deletedAt], it marks the row deleted.
  void timestamp<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    int? precision,
    bool changedAt = false,
    bool deletedAt = false,
  }) {}

  /// Declares an `interval` column, a `Duration`, limited to [fields] when
  /// given, such as `day to second`.
  void interval<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    String? fields,
  }) {}

  /// Declares a `bytea` column, a `Uint8List`.
  void bytea<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `bit(length)` column, a `String` of exactly [length] `0` and
  /// `1`.
  void bit<T extends Object?>(
    String field,
    int length, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `bit varying` column, a `String` of `0` and `1`, of at most
  /// [length] of them when given.
  void varbit<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
    int? length,
  }) {}

  /// Declares an `inet` column, the `InternetAddress` of a host.
  void inet<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `cidr` column, a network, a `PgCidr`.
  void cidr<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `macaddr` column, a `MacAddress`.
  void macaddr<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `macaddr8` column, a `MacAddress` of eight bytes.
  void macaddr8<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `json` column, a `Map<String, Object?>` by default, or [T]: a
  /// list, any JSON value as `Object`, or a model with `toJson`.
  ///
  /// Postgres keeps the text as written and compares nothing in it.
  void json<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `jsonb` column, a `Map<String, Object?>` by default, or [T]:
  /// a list, any JSON value as `Object`, or a model with `toJson`.
  ///
  /// A query compares it by its content.
  void jsonb<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares an `xml` column, a `String`.
  void xml<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `tsvector` column, a `String` in the form Postgres writes.
  void tsvector<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `tsquery` column, a `String` in the form Postgres writes.
  void tsquery<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `point` column, a `PgPoint`.
  void point<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `line` column, a `String` in the form Postgres writes.
  void line<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares an `lseg` column, a `String` in the form Postgres writes.
  void lseg<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `box` column, a `String` in the form Postgres writes.
  void box<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `path` column, a `String` in the form Postgres writes.
  void path<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `polygon` column, a `String` in the form Postgres writes.
  void polygon<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `circle` column, a `String` in the form Postgres writes.
  void circle<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares an `int4range` column, a `PgRange<int>`.
  void intRange<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares an `int8range` column, a `PgRange<int>`.
  void bigintRange<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `numrange` column, a `PgRange<Decimal>`.
  void numericRange<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `daterange` column, a `PgRange<DateTime>`.
  void dateRange<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `tsrange` column, a `PgRange<DateTime>`.
  void timestampRange<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `tstzrange` column, a `PgRange<DateTime>`, which an `exclude`
  /// of the table keeps from overlapping.
  void timestamptzRange<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a `pg_lsn` column, a `String` in the form Postgres writes.
  void pgLsn<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a column of a Postgres enum, the Dart enum [T] written by the
  /// names of its values.
  ///
  /// The type is named after the enum in snake case, `OrderStatus` giving
  /// `order_status`, and `createSql` creates it with the values in order;
  /// a new value then takes an `ALTER TYPE` in a migration, where a `text`
  /// column holding the enum takes none.
  void enumeration<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}

  /// Declares a column of a composite type, the model [T] of a function
  /// that declares it with `compositeType`, such as `Address`.
  ///
  /// `createSql` creates the type before the table; the column is read
  /// and written, never filtered.
  void composite<T extends Object?>(
    String field, {
    bool primary = false,
    bool nullable = false,
    bool unique = false,
    bool index = false,
    bool array = false,
    Object? defaultsTo,
    Check? check,
    Ref? references,
    bool owner = false,
    Members? members,
    bool secret = false,
    Grantee? readableBy,
    Generated? generated,
    String? columnName,
  }) {}
}
