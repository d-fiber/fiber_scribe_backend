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

import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/clients/postgres/sql/sql_literal.dart';

/// The SQL of the JSON of the row [record], `to_jsonb(record)`, with the
/// value of each column of [values] replaced by its SQL.
///
/// `to_jsonb` writes a `numeric` as a JSON number, which a reader parses
/// into a floating point and rounds; a column read through this keeps its
/// digits as text, and a column whose readers are limited can be replaced
/// by a `CASE`. A query, the capture of a reaction and the export of an
/// owner all read rows this way, so they agree on what a row looks like.
///
/// ```dart
/// rowJsonSql('t', {'total': textValueSql('t', 'total')});
/// // to_jsonb(t) || jsonb_build_object('total', t."total"::text)
/// ```
String rowJsonSql(String record, Map<String, String> values) {
  if (values.isEmpty) return 'to_jsonb($record)';
  final pairs = [
    for (final MapEntry(key: column, value: sql) in values.entries)
      '${SqlLiteral.quote(column)}, $sql',
  ];
  return 'to_jsonb($record) || jsonb_build_object(${pairs.join(', ')})';
}

/// The SQL of the value of [column] of the row [record] as text, such as
/// `t."total"::text`, which [rowJsonSql] takes for a `numeric` column.
String textValueSql(String record, String column) =>
    '$record.${SqlIdentifier.quote(column)}::text';
