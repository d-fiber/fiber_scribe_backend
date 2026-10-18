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
import 'package:scribe/src/clients/postgres/protection/owner/scope_setting.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';

/// The soft delete of a row of [parent] carried to the rows of [child]
/// that reference it: a trigger on [parent] marks them deleted at the same
/// time, and restores those it marked when the row is restored.
///
/// With a hard delete, `ON DELETE CASCADE` removes the dependent rows. A
/// soft delete only updates the parent, so Postgres cascades nothing, and
/// the children of a deleted row would stay visible. A trigger carries the
/// mark down, past the owner filter, so it reaches children owned by
/// another account as the hard cascade would.
///
/// It is a `plpgsql` function and an `AFTER UPDATE OF` trigger on
/// [parent], both named [name]. [body] is what `Postgres.verify` compares
/// with the function Postgres holds, and [statements] create or replace
/// both.
///
/// Nobody writes one by hand: `TableSchema.softCascades` derives one from
/// each reference with `OnChange.cascade` between two tables that both
/// delete softly, such as this one:
///
/// ```dart
/// const cascade = SoftCascade(
///   child: 'comments',
///   reference: 'post_id',
///   childDeletedAt: 'deleted_at',
///   parent: 'posts',
///   parentKey: 'id',
///   parentDeletedAt: 'deleted_at',
/// );
///
/// cascade.name; // 'comments_post_id_soft_delete'
/// ```
@immutable
final class SoftCascade {
  /// The cascade from [parent], keyed by [parentKey] and marked by
  /// [parentDeletedAt], to [child], which references it by [reference] and
  /// is marked by [childDeletedAt], its time of change [childChangedAt] and
  /// its version [childVersion] kept as an update keeps them.
  const SoftCascade({
    required this.child,
    required this.reference,
    required this.childDeletedAt,
    required this.parent,
    required this.parentKey,
    required this.parentDeletedAt,
    this.childChangedAt,
    this.childVersion,
  });

  /// The table that references [parent], by its name in Postgres.
  final String child;

  /// The column of [child] that holds the key of [parent].
  final String reference;

  /// The column that marks a row of [child] deleted.
  final String childDeletedAt;

  /// The time of change of [child], set when a row is marked, or null.
  final String? childChangedAt;

  /// The version of [child], counted when a row is marked, or null.
  final String? childVersion;

  /// The table whose soft delete cascades, by its name in Postgres.
  final String parent;

  /// The key column of [parent] that [reference] holds.
  final String parentKey;

  /// The column that marks a row of [parent] deleted.
  final String parentDeletedAt;

  /// The name of the trigger and of its function,
  /// `<child>_<reference>_soft_delete` cut to the 63 bytes of a Postgres
  /// name.
  String get name => SqlIdentifier.bounded('${child}_${reference}_soft_delete');

  /// The body of the function, which `Postgres.verify` compares with the
  /// one the database holds.
  ///
  /// It runs past the owner filter, `fiber.scope` set to `system` for the
  /// time of its updates and given back after: a row marked deleted takes
  /// every row that depends on it, whoever owns them, as a hard delete with
  /// `ON DELETE CASCADE` would. A row restored restores only the rows
  /// marked at the same instant, not those deleted on their own before.
  String get body {
    String q(String name) => SqlIdentifier.quote(name);
    final also = [
      if (childChangedAt case final column?) ', ${q(column)} = now()',
      if (childVersion case final column?) ', ${q(column)} = ${q(column)} + 1',
    ].join();
    return '''
DECLARE
  previous text := ${ScopeSetting.scope.currentSql};
BEGIN
  PERFORM set_config('${ScopeSetting.scope}', 'system', true);
  IF NEW.${q(parentDeletedAt)} IS NOT NULL AND OLD.${q(parentDeletedAt)} IS NULL THEN
    UPDATE ${q(child)} SET ${q(childDeletedAt)} = NEW.${q(parentDeletedAt)}$also
      WHERE ${q(reference)} = NEW.${q(parentKey)} AND ${q(childDeletedAt)} IS NULL;
  ELSIF NEW.${q(parentDeletedAt)} IS NULL AND OLD.${q(parentDeletedAt)} IS NOT NULL THEN
    UPDATE ${q(child)} SET ${q(childDeletedAt)} = NULL$also
      WHERE ${q(reference)} = NEW.${q(parentKey)} AND ${q(childDeletedAt)} = OLD.${q(parentDeletedAt)};
  END IF;
  PERFORM set_config('${ScopeSetting.scope}', coalesce(previous, ''), true);
  RETURN NULL;
END
''';
  }

  /// The statements that create the function and its trigger, or replace
  /// them, one by one, without their semicolons.
  ///
  /// They are three: `CREATE OR REPLACE FUNCTION`, a `DROP TRIGGER IF
  /// EXISTS`, and `CREATE TRIGGER`, so running them again replaces the
  /// trigger instead of failing on it.
  List<String> get statements {
    final quoted = SqlIdentifier.quote(name);
    final table = SqlIdentifier.quote(parent);
    final function =
        'CREATE OR REPLACE FUNCTION $quoted() RETURNS trigger '
        'LANGUAGE plpgsql AS \$fiber\$$body\$fiber\$';
    final trigger =
        'CREATE TRIGGER $quoted AFTER UPDATE OF '
        '${SqlIdentifier.quote(parentDeletedAt)} ON $table '
        'FOR EACH ROW EXECUTE FUNCTION $quoted()';
    return [function, 'DROP TRIGGER IF EXISTS $quoted ON $table', trigger];
  }

  /// [statements] as a script, each ended by a semicolon, to copy into a
  /// migration.
  String get createSql => '${statements.join(';\n')};';
}
