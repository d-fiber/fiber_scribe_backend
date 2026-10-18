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
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/clients/postgres/sql/sql_literal.dart';

/// A Postgres enum a table uses, with the values of its Dart enum.
///
/// A column of a Dart enum stored as an enum of Postgres refuses a value
/// the code does not know, which a `text` column would accept.
///
/// It holds the name of the type and its values in order. [createSql]
/// writes `CREATE TYPE ... AS ENUM`, which `TableSchema.createSql` puts
/// before the table, and `Postgres.verify` checks that the type exists and
/// holds every value.
///
/// The generated code lists it in `TableSchema.enums`:
///
/// ```dart
/// const EnumSchema('order_status', ['draft', 'paid', 'shipped']).createSql;
/// // CREATE TYPE "order_status" AS ENUM ('draft', 'paid', 'shipped');
/// ```
@immutable
final class EnumSchema {
  /// The enum [name] of [values], in order.
  const EnumSchema(this.name, this.values);

  /// The name of the type in Postgres.
  final String name;

  /// The values, the names of the cases of the Dart enum, in the order
  /// Postgres sorts them.
  final List<String> values;

  /// The statement that creates the type, each value quoted as a string.
  String get createSql =>
      'CREATE TYPE ${SqlIdentifier.quote(name)} AS ENUM '
      '(${values.map(SqlLiteral.quote).join(', ')});';
}

/// A Postgres composite type a table uses, with the fields of its model.
///
/// A value made of several fields, such as an address, read and written as
/// one model, keeps its fields typed in Postgres rather than hidden in a
/// `jsonb` that accepts any shape.
///
/// It holds the name of the type and its fields with their SQL types.
/// [createSql] writes `CREATE TYPE ... AS (...)`, which
/// `TableSchema.createSql` puts before the table.
///
/// The generated code lists it in `TableSchema.composites`:
///
/// ```dart
/// const CompositeSchema('address', [('street', 'text'), ('zip', 'text')])
///     .createSql;
/// // CREATE TYPE "address" AS ("street" text, "zip" text);
/// ```
@immutable
final class CompositeSchema {
  /// The composite type [name] of [fields], by name and SQL type.
  const CompositeSchema(this.name, this.fields);

  /// The name of the type in Postgres.
  final String name;

  /// The fields, by name, with their SQL type, in the order of the columns
  /// of the declaration.
  final List<(String, String)> fields;

  /// The statement that creates the type.
  String get createSql =>
      'CREATE TYPE ${SqlIdentifier.quote(name)} AS '
      '(${fields.map((field) => '${SqlIdentifier.quote(field.$1)} ${field.$2}').join(', ')});';
}
