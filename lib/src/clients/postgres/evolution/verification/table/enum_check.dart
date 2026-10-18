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

part of '../verification.dart';

/// The Postgres enums the columns use: each exists and holds every value
/// of the model.
///
/// A missing enum comes with its `CREATE TYPE`, a missing value with its
/// `ALTER TYPE ... ADD VALUE`. A value the database has and the model does
/// not is no difference: Postgres cannot drop one, and the model only
/// writes the values it knows.
final class EnumCheck extends TableCheck {
  /// The check of the enums.
  const EnumCheck();

  @override
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    TableSchema schema,
  ) async => [
    for (final type in schema.enums) ...await _of(pool, type),
  ];

  /// The differences of the enum [type].
  static Future<List<SchemaDifference>> _of(
    pg.Session session,
    EnumSchema type,
  ) async {
    final rows = await session.execute(
      pg.Sql(
        'SELECT e.enumlabel::text FROM pg_enum e JOIN pg_type t ON t.oid = e.enumtypid '
        r'WHERE t.typname = $1 AND t.typnamespace = current_schema()::regnamespace '
        'ORDER BY e.enumsortorder',
        types: [pg.Type.text],
      ),
      parameters: [type.name],
    );
    final actual = [for (final row in rows) row[0]! as String];
    if (actual.isEmpty) {
      return [
        SchemaDifference(
          'the enum ${type.name} does not exist',
          type.createSql,
        ),
      ];
    }
    final name = SqlIdentifier.quote(type.name);
    return [
      for (final value in type.values.where((value) => !actual.contains(value)))
        SchemaDifference(
          'the enum ${type.name} has no value $value',
          "ALTER TYPE $name ADD VALUE '$value';",
        ),
    ];
  }
}
