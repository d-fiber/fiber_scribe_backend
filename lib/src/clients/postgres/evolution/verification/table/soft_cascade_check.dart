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

/// The triggers that carry a soft delete to the rows that cascade from it:
/// each exists on its parent, with the function the model writes.
///
/// The body of the trigger function, `prosrc`, is compared with the model's
/// as text. A missing or different one comes with the SQL that creates the
/// function and the trigger again.
final class SoftCascadeCheck extends TableCheck {
  /// The check of the soft cascades.
  const SoftCascadeCheck();

  @override
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    TableSchema schema,
  ) async => [
    for (final cascade in schema.softCascades) ...await _of(pool, cascade),
  ];

  /// The difference of [cascade], when its trigger is missing or not the
  /// one of the model.
  static Future<List<SchemaDifference>> _of(
    pg.Session session,
    SoftCascade cascade,
  ) async {
    final rows = await session.execute(
      pg.Sql(
        'SELECT p.prosrc FROM pg_trigger t JOIN pg_proc p ON p.oid = t.tgfoid '
        'JOIN pg_class c ON c.oid = t.tgrelid '
        r'WHERE t.tgname = $1 AND c.relname = $2 '
        'AND c.relnamespace = current_schema()::regnamespace',
        types: [pg.Type.text, pg.Type.text],
      ),
      parameters: [cascade.name, cascade.parent],
    );
    if (rows.isNotEmpty && rows.single[0] == cascade.body) return const [];
    final state = rows.isEmpty ? 'is missing' : 'is not the one of the model';
    final difference = SchemaDifference(
      'the soft delete of ${cascade.parent} does not reach '
      '${cascade.child}: the trigger ${cascade.name} $state, so a '
      '${cascade.parent} row marked deleted leaves its ${cascade.child} rows '
      'visible',
      cascade.createSql,
    );
    return [difference];
  }
}
