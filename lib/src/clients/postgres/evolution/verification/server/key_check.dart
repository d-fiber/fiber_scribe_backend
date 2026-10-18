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

/// The keys the columns rely on: those of `DATABASE_ENCRYPTION_KEYS` for
/// an encrypted column, `DATABASE_SEARCH_KEY` for a searchable one.
///
/// A column without its key cannot be read nor written, so the server does
/// not start rather than fail at the first row. It reads the configuration,
/// not the database, and names each column that lacks its key, such as
/// `- patients.national_id is encrypted, and DATABASE_ENCRYPTION_KEYS is not
/// set.`; no SQL closes it.
final class KeyCheck extends ServerCheck {
  /// The check of the keys.
  const KeyCheck();

  @override
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    List<TableSchema> schemas,
  ) async => [
    if (!ColumnKeys.configured)
      for (final schema in schemas)
        for (final column in schema.columns)
          if (column.encrypted)
            _keyless(schema, column, 'encrypted', 'DATABASE_ENCRYPTION_KEYS'),
    if (!SearchKey.configured)
      for (final schema in schemas)
        for (final column in schema.columns)
          if (column.searchIndex != null)
            _keyless(schema, column, 'searchable', 'DATABASE_SEARCH_KEY'),
  ];

  /// The difference of [column] of [schema], which is [what] and needs the
  /// key of [variable], not set.
  static SchemaDifference _keyless(
    TableSchema schema,
    ColumnSchema column,
    String what,
    String variable,
  ) => SchemaDifference.note(
    '${schema.name}.${column.name} is $what, and $variable is not set.',
  );
}
