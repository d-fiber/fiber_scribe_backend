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

import 'package:fiber_scribe_backend/src/clients/postgres/evolution/schema_difference.dart';
import 'package:test/test.dart';

void main() {
  test('writes a difference with its SQL on the line after a colon', () {
    const missing = SchemaDifference(
      'orders.note does not exist',
      'ALTER TABLE "orders" ADD COLUMN "note" text;',
    );
    expect(
      '$missing',
      '- orders.note does not exist:\n'
          'ALTER TABLE "orders" ADD COLUMN "note" text;',
    );
    expect(SchemaDifference.parse('$missing'), missing);
  });

  test('writes a note as a sentence alone, and reads it back', () {
    const note = SchemaDifference.note('the server connects as root.');
    expect('$note', '- the server connects as root.');
    expect(SchemaDifference.parse('$note'), note);
    expect(SchemaDifference.parse('$note').sql, isNull);
  });

  test('reads back a multi-line SQL with a colon in its words', () {
    const security = SchemaDifference(
      'orders keeps its rows: its row-level security is not enabled',
      'DROP POLICY "a" ON "orders";\n'
          'ALTER TABLE "orders" ENABLE ROW LEVEL SECURITY;',
    );
    expect(SchemaDifference.parse('$security'), security);
  });
}
