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

/// A rule between several columns of a row, written as a `CHECK` of the
/// table.
///
/// A booking that ends before it starts, or a payment that names both a
/// card and a transfer, is refused by no single column, and a check in the
/// code misses the rows written by anything else.
///
/// Postgres refuses a row that breaks the rule, and the write is a
/// `conflict` failure. A null value passes, as SQL reads a `CHECK`. The
/// columns are named by their field, and the generator of `scribe_cli` refuses
/// one the table does not have, or fields that cannot be compared.
///
/// A table takes one `rule` per rule:
///
/// ```dart
/// @database
/// DatabaseClient bookings(DatabaseClientBuilder t) => t
///   ..columns((c) => c ...)
///   ..rule(Rule.before('startsAt', 'endsAt'))
///   ..rule(Rule.oneOf(['cardId', 'transferId']));
/// ```
@immutable
final class Rule {
  /// The value of [first] is below the value of [second].
  const Rule.before(String this.first, String this.second)
    : kind = 'before',
      fields = const [],
      sql = null;

  /// The value of [first] is at most the value of [second].
  const Rule.notAfter(String this.first, String this.second)
    : kind = 'notAfter',
      fields = const [],
      sql = null;

  /// Exactly one of [fields] is not null.
  const Rule.oneOf(this.fields)
    : kind = 'oneOf',
      first = null,
      second = null,
      sql = null;

  /// A condition written in SQL over the columns of the row, which nothing
  /// checks: the last resort when no other form says it.
  const Rule.sql(String this.sql)
    : kind = 'sql',
      fields = const [],
      first = null,
      second = null;

  /// The rule: `before`, `notAfter`, `oneOf` or `sql`.
  final String kind;

  /// The field compared on the left of a [Rule.before] or [Rule.notAfter],
  /// or null.
  final String? first;

  /// The field compared on the right, or null.
  final String? second;

  /// The fields of a [Rule.oneOf], or empty.
  final List<String> fields;

  /// The SQL of a [Rule.sql], or null.
  final String? sql;
}
