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

/// The query of a view, written by the generator of `scribe_cli` from the
/// `view` or the `materializedView` of a table of `scribe.yaml`.
///
/// A model read from a view has no table to create, but the query still
/// has to reach the database, and `Postgres.verify` still has to notice a
/// view that is missing, of the wrong kind, or whose columns differ from
/// the fields of the model.
///
/// It holds the query, copied as the declaration wrote it, and whether the view
/// is materialized. A plain view is created
/// `WITH (security_invoker = true)`, so the row-level security of the
/// tables it reads applies to its caller, while a materialized one holds
/// rows computed by a refresh, which no row-level security filters.
///
/// The generated code sets it on `TableSchema.view`:
///
/// ```dart
/// const view = ViewSchema(
///   'SELECT owner_id, count(*)::int AS orders FROM orders GROUP BY owner_id',
///   materialized: true,
/// );
/// ```
@immutable
final class ViewSchema {
  /// The view of [sql], materialized when [materialized], plain by default.
  const ViewSchema(this.sql, {this.materialized = false});

  /// The query of the view, a `SELECT` without its final semicolon.
  final String sql;

  /// Whether the rows are held by Postgres and computed again only by a
  /// refresh, rather than at each read.
  final bool materialized;
}
