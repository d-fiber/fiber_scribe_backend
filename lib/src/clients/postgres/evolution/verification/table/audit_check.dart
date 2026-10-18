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

/// The trigger that writes the history of an audited table: it exists, and
/// calls the history function with the arguments of the model.
///
/// It runs only on a table declared `audited`, and compares the end of
/// `pg_get_triggerdef` with the call the model writes, so a trigger that
/// hides other columns counts as different. The SQL drops the trigger when
/// there is one, then creates the model's.
final class AuditCheck extends TableCheck {
  /// The check of the history.
  const AuditCheck();

  @override
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    TableSchema schema,
  ) async {
    if (!schema.audited) return const [];
    final rows = await pool.execute(
      pg.Sql(
        'SELECT pg_get_triggerdef(t.oid) FROM pg_trigger t '
        'JOIN pg_class c ON c.oid = t.tgrelid '
        r'WHERE t.tgname = $1 AND c.relname = $2 '
        'AND c.relnamespace = current_schema()::regnamespace',
        types: [pg.Type.text, pg.Type.text],
      ),
      parameters: [schema.auditTrigger, schema.name],
    );
    final definition = rows.isEmpty ? null : rows.single[0]! as String;
    if (definition != null && definition.endsWith(schema.auditCall)) {
      return const [];
    }
    final quoted = SqlIdentifier.quote(schema.auditTrigger);
    final state = definition == null
        ? 'is missing'
        : 'is not the one of the model';
    final drop = definition == null
        ? ''
        : 'DROP TRIGGER $quoted ON ${SqlIdentifier.quote(schema.name)};\n';
    final difference = SchemaDifference(
      '${schema.name} is audited, and the trigger ${schema.auditTrigger} '
          '$state, so its changes leave no history',
      '$drop${schema.auditSql}',
    );
    return [difference];
  }
}
