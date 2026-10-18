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

import 'package:scribe/src/clients/postgres/schema/on_change.dart';
import 'package:scribe/src/clients/postgres/schema/policy_schema.dart';
import 'package:scribe/src/clients/postgres/sql/sql_statement.dart';
import 'package:scribe/src/clients/postgres/table/condition/condition.dart';
import 'package:test/test.dart';

String _sqlOf(Condition condition) {
  final statement = SqlStatement();
  condition.writeTo(statement);
  return statement.text;
}

void main() {
  test('writes each array operator between the column and the list', () {
    expect(
      _sqlOf(const ArrayComparison('tags', ArrayOperator.overlaps, ['a'])),
      r'"tags" && $1',
    );
    expect(
      _sqlOf(const ArrayComparison('tags', ArrayOperator.contains, ['a'])),
      r'"tags" @> $1',
    );
  });

  test('casts the parameter of each json operator to the type it needs', () {
    expect(
      _sqlOf(const JsonComparison('extra', JsonOperator.hasKey, 'gift')),
      r'"extra" ? $1::text',
    );
    expect(
      _sqlOf(const JsonComparison('extra', JsonOperator.contains, '{}')),
      r'"extra" @> $1::jsonb',
    );
  });

  test('writes the clause of a referential action, none for no action', () {
    expect(OnChange.cascade.clause('DELETE'), ' ON DELETE CASCADE');
    expect(OnChange.setNull.clause('UPDATE'), ' ON UPDATE SET NULL');
    expect(OnChange.noAction.clause('DELETE'), isEmpty);
  });

  test('writes each policy test as an IS test', () {
    expect(PolicyTest.values.map((test) => test.sql), [
      'IS TRUE',
      'IS FALSE',
      'IS NULL',
      'IS NOT NULL',
    ]);
  });
}
