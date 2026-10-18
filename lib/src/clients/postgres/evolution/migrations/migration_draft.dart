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
import 'package:scribe/src/clients/postgres/evolution/schema_difference.dart';

/// The draft of the next migration, written from the differences
/// `Postgres.differences` names between the models and the database.
///
/// A model changes in one line, and the SQL that brings the database along
/// is to be written by hand, where a column or an index is easily forgotten,
/// while the differences already carry that SQL.
///
/// [sql] gathers the SQL of every difference that has one, in their
/// order, and [notes] the differences that have none and ask for a
/// decision, such as a column of the database the model no longer writes.
/// It is a draft: `scribe db draft` writes it as the next version folder
/// of `migrations/`, where it is read and adjusted before it runs.
///
/// Against a migrated development database, the draft reads this way:
///
/// ```dart
/// final draft = MigrationDraft.of(await Postgres.differences(modelTables));
/// File('migrations/v4/add_order_note.sql').writeAsStringSync(draft.file);
/// ```
@immutable
final class MigrationDraft {
  /// The draft of [differences], each `- what:` then its SQL, if any, as
  /// `Postgres.differences` answers them.
  factory MigrationDraft.of(List<String> differences) {
    final sql = <String>[];
    final notes = <String>[];
    for (final text in differences) {
      switch (SchemaDifference.parse(text)) {
        case SchemaDifference(sql: final closing?):
          sql.add(closing);
        case SchemaDifference(:final what):
          notes.add(what);
      }
    }
    return MigrationDraft._(sql, notes);
  }

  /// A draft of [sql] and [notes], already split by [MigrationDraft.of].
  const MigrationDraft._(this.sql, this.notes);

  /// The SQL of each difference that has one, in order.
  final List<String> sql;

  /// The differences that have no SQL, each a sentence.
  final List<String> notes;

  /// Whether the database already matches the models.
  bool get isEmpty => sql.isEmpty && notes.isEmpty;

  /// The text of the `.sql` file of this draft, its [sql] one difference
  /// after the other, ending with a newline.
  ///
  /// The SQL is written as it is, so a backslash or a dollar of a regular
  /// expression or a function body reads the same in the file as in the
  /// database.
  ///
  /// ```dart
  /// MigrationDraft.of([
  ///   '- column note is missing:\nALTER TABLE orders ADD COLUMN note text;',
  /// ]).file;
  /// // 'ALTER TABLE orders ADD COLUMN note text;\n'
  /// ```
  String get file => '${sql.join('\n')}\n';
}
