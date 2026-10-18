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

/// What happens to a referencing row when the row it points at is deleted
/// or its key changes.
///
/// A row that points at a deleted row either goes with it, keeps an empty
/// reference, or blocks the delete, and the right answer depends on the
/// relation: the lines of an order go with it, an order outlives the coupon
/// it used. Saying it on the foreign key lets Postgres apply it to every
/// writer.
///
/// Each case is the words of the `ON DELETE` or `ON UPDATE` clause of the
/// foreign key. [cascade] from a table that deletes softly, through a
/// `deletedAt` column, marks the referencing rows deleted too and restores
/// them with it, and the generator of `scribe_cli` then requires the
/// referencing table to have a `deletedAt` column of its own.
///
/// The `references` and the `foreignKeys` of a table of `scribe.yaml` take
/// it by its name, and the generated `ForeignKey` carries it to
/// `CREATE TABLE`:
///
/// ```yaml
/// orderId: { type: uuid, references: orders, onDelete: cascade }
/// couponId: { type: uuid, nullable: true, references: coupons, onDelete: setNull }
/// ```
enum OnChange {
  /// The change is refused while a row points at it.
  restrict('RESTRICT'),

  /// The referencing row is deleted, or its column follows the new key.
  cascade('CASCADE'),

  /// The referencing column is set to null.
  setNull('SET NULL'),

  /// The referencing column is set to its default.
  setDefault('SET DEFAULT'),

  /// The change is refused at the end of the statement.
  noAction('NO ACTION');

  /// A case written [sql] in the clause.
  const OnChange(this.sql);

  /// The words of the clause in SQL.
  final String sql;

  /// The clause that applies this case on [event], `DELETE` or `UPDATE`,
  /// with its leading space, or nothing for [noAction], which Postgres
  /// applies when no clause is written.
  ///
  /// ```dart
  /// OnChange.cascade.clause('DELETE'); //  ON DELETE CASCADE
  /// OnChange.noAction.clause('DELETE'); // (empty)
  /// ```
  String clause(String event) => this == noAction ? '' : ' ON $event $sql';
}
