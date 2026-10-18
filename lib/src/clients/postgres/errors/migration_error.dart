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

import 'package:scribe/src/types/errors/programming_error.dart';

/// Migrations that cannot be applied as declared.
///
/// A migration is recorded in `__migrations__` with its number and the
/// checksum of its SQL. Editing, removing or moving one after it ran would
/// leave databases that ran the old step and databases that run the new one
/// with two schemas under the same number, and nothing would tell them
/// apart. The start-up stops instead, with the fix in the message.
///
/// It is a [ProgrammingError], thrown by `Migrations.read`, by
/// `Migrations.register` and by the migrator during `Postgres.migrate`, and
/// the server does not start. The message names the owner, the number and
/// the names involved, or the path of a file, never the SQL.
///
/// Nothing catches it: the fix is in the code, such as the second register
/// below, which reuses the owner of the first:
///
/// ```dart
/// Migrations.register('app', appMigrations);
/// Migrations.register('app', moreMigrations); // throws MigrationError.duplicate
/// ```
final class MigrationError extends ProgrammingError {
  /// An error for the migration [version] of [owner], applied as
  /// [applied], whose SQL is not the one applied, now named [current].
  MigrationError.changed(
    String owner,
    int version,
    String applied,
    String current,
  ) : super(
        'The migration $version of $owner was applied as "$applied", and '
        '${applied == current ? 'its SQL changed since' : 'is now "$current"'}.\n'
        'A published migration is never edited, inserted, removed or moved: '
        'add a new one at the end of the list instead.',
      );

  /// An error for the migration [version] of [owner], applied as [name],
  /// that its list no longer holds.
  MigrationError.missing(String owner, int version, String name)
    : super(
        'The migration $version of $owner was applied as "$name", and its '
        'list stops before it.\n'
        'A published migration is never removed: put it back at the end.',
      );

  /// An error for a `migrations/` folder that `Migrations.read` cannot
  /// read as versions, its [message] naming the path and the fix.
  MigrationError.folder(super.message);

  /// An error for [owner] registering its migrations twice.
  MigrationError.duplicate(String owner)
    : super('The migrations of $owner are registered twice.');
}
