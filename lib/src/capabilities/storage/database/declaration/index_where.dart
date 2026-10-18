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

/// The rows a partial index or a partial unique rule holds.
///
/// A partial index holds only the rows a read looks for, such as those not
/// deleted, so it is smaller, and a unique one lets a deleted row keep a
/// value a live row takes again.
///
/// The column is named by its field, and the generator of `scribe_cli` refuses
/// one the table does not have. [IndexWhere.sql] is written as given and not
/// checked.
///
/// An `index` or a `unique` of a table takes it as `where`:
///
/// ```dart
/// ..index(['ownerId'], where: IndexWhere.isNull('deletedAt'))
/// ```
@immutable
final class IndexWhere {
  /// The rows whose [field] is null, such as those not deleted.
  const IndexWhere.isNull(String this.field) : notNull = false, sql = null;

  /// The rows whose [field] is not null.
  const IndexWhere.isNotNull(String this.field) : notNull = true, sql = null;

  /// The rows that meet the SQL condition [sql], which nothing checks: the
  /// last resort when the other forms do not say it.
  const IndexWhere.sql(String this.sql) : field = null, notNull = false;

  /// The field checked for null, or null for a [IndexWhere.sql].
  final String? field;

  /// Whether the field is required not to be null.
  final bool notNull;

  /// The SQL of a [IndexWhere.sql], or null.
  final String? sql;
}
