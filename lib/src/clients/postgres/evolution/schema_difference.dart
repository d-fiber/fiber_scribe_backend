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

/// One difference between a model and the database: what differs, and the
/// SQL that closes it when there is one.
///
/// A check of the catalog finds the difference, `Postgres.verify` names it
/// when the server refuses to start, and `MigrationDraft` turns its SQL
/// into the next migration. Kept as a value until it is shown, the SQL
/// never has to be cut back out of a sentence; its text, [toString], is the
/// line `Postgres.differences` answers, `- what:` and the SQL on the next
/// line, or `- what` alone, a full sentence, when no SQL closes it.
///
/// A check builds one per difference, and [SchemaDifference.parse] reads
/// its text back:
///
/// ```dart
/// final missing = SchemaDifference(
///   'orders.note does not exist',
///   'ALTER TABLE "orders" ADD COLUMN "note" text;',
/// );
/// '$missing'; // '- orders.note does not exist:\nALTER TABLE "orders" ADD COLUMN "note" text;'
/// SchemaDifference.parse('$missing').sql; // 'ALTER TABLE "orders" ADD COLUMN "note" text;'
/// ```
@immutable
final class SchemaDifference {
  /// The difference [what], closed by [sql].
  const SchemaDifference(this.what, String this.sql);

  /// The difference [what], a full sentence that no SQL closes: it asks for
  /// a decision, or for a change outside the database.
  const SchemaDifference.note(this.what) : sql = null;

  /// The difference whose text is [text], as [toString] writes it.
  ///
  /// A text without the line break after a colon is a note; a leading
  /// `- ` is dropped either way.
  factory SchemaDifference.parse(String text) {
    final colon = text.indexOf(':\n');
    final what = text.startsWith('- ')
        ? text.substring(2, colon < 0 ? null : colon)
        : text.substring(0, colon < 0 ? null : colon);
    if (colon < 0) return SchemaDifference.note(what);
    return SchemaDifference(what, text.substring(colon + 2).trim());
  }

  /// What differs, in words, such as `orders.note does not exist`.
  final String what;

  /// The SQL that closes the difference, or null for a note.
  final String? sql;

  @override
  String toString() => sql == null ? '- $what' : '- $what:\n$sql';

  @override
  bool operator ==(Object other) =>
      other is SchemaDifference && other.what == what && other.sql == sql;

  @override
  int get hashCode => Object.hash(what, sql);
}
