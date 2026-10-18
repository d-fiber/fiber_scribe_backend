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

/// The role the server connects as, which row-level security must hold.
///
/// A superuser, or a role with `BYPASSRLS`, reads every row of a table
/// that keeps its rows from some callers, whatever its policy, so the
/// second barrier would not be there. It is checked as soon as one table
/// keeps its rows, from `rolsuper` and `rolbypassrls` of `pg_roles`, and its
/// one difference names the role; no SQL closes it, since the fix is the
/// role in `DATABASE_URL`.
final class RoleCheck extends ServerCheck {
  /// The check of the role.
  const RoleCheck();

  @override
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    List<TableSchema> schemas,
  ) async {
    if (!schemas.any((schema) => schema.guarded)) return const [];
    final row = (await pool.execute(
      'SELECT current_user::text, rolsuper, rolbypassrls FROM pg_roles '
      'WHERE rolname = current_user',
    )).single;
    if (row[1] != true && row[2] != true) return const [];
    final power = row[1] == true ? 'SUPERUSER' : 'BYPASSRLS';
    final difference = SchemaDifference.note(
      'the server connects as ${row[0]}, a role that row-level security '
      'does not hold ($power), so an owned table would have no second '
      'barrier: connect as a role without SUPERUSER nor BYPASSRLS, which '
      'owns the tables.',
    );
    return [difference];
  }
}
