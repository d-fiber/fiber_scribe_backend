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

import 'dart:async';
import 'dart:convert';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../models/gen/capabilities/database.dart';

/// The tables of the shop models, with the indexes, the row-level security
/// and the history the tests read.
final shopMigrations = [
  Migration('createorderTable', '''
CREATE TABLE customers (id uuid PRIMARY KEY);
CREATE TABLE orders (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES customers (id) ON DELETE CASCADE,
  status text NOT NULL,
  total integer NOT NULL CHECK (total >= 0),
  note text,
  extra jsonb,
  api_token text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX orders_owner_id ON orders (owner_id);
CREATE INDEX orders_status ON orders (status);
CREATE INDEX orders_by_date ON orders (owner_id, created_at DESC);
CREATE UNIQUE INDEX orders_note ON orders (owner_id, note) WHERE note IS NOT NULL;
CREATE TABLE notes (
  id uuid PRIMARY KEY,
  body text NOT NULL UNIQUE,
  order_id uuid REFERENCES orders (id) ON DELETE CASCADE,
  version integer NOT NULL DEFAULT 1,
  changed_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE order_lines (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES customers (id) ON DELETE CASCADE,
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
  quantity integer NOT NULL
);
CREATE INDEX order_lines_owner_id ON order_lines (owner_id);
CREATE INDEX order_lines_order_id ON order_lines (order_id);
CREATE INDEX notes_order_id ON notes (order_id);
${orderTable.schema.rowSecuritySql()}
${orderTable.schema.auditSql}
${orderLineTable.schema.rowSecuritySql()}
${teamTable.schema.createSql}
${teamMemberTable.schema.createSql}
${documentTable.schema.createSql}
${articleTable.schema.createSql}
${announcementTable.schema.createSql}
${favoriteTable.schema.createSql}
${noteTagTable.schema.createSql}
${favoriteNoteTable.schema.createSql}
${bookingTable.schema.createSql}
${orderTotalTable.schema.createSql}
${orderCountTable.schema.createSql}
'''),
];

/// A customer the tests write as.
final alice = CustomerId(Identifier.next());

/// A second customer, whose rows [alice] must not reach.
final bob = CustomerId(Identifier.next());

/// Runs [body] in a request whose caller is [caller].
Future<T> asCaller<T>(Caller caller, Future<T> Function() body) {
  final scope = RequestScope(requestId: 'req-${Identifier.next()}')..identify(caller);
  return RequestScope.run(scope, body);
}

/// A signed-in caller of the role `user`, of identifier [id].
AuthenticatedCaller account(String id) => AuthenticatedCaller(id: id, role: 'user');

/// An order to write, of [status] and [total], owned by [ownerId] when
/// given.
OrderDraft orderDraft({
  String status = 'new',
  int total = 100,
  CustomerId? ownerId,
}) => OrderDraft(
  id: OrderId(Identifier.next()),
  status: status,
  total: total,
  ownerId: ownerId,
);

/// A note of [body] to write, on the order [orderId] when given.
NoteDraft noteDraft(String body, {OrderId? orderId}) =>
    NoteDraft(id: NoteId(Identifier.next()), body: body, orderId: orderId);

/// The value of [result], which the test expects to succeed.
T ok<T>(WriteResult<T> result) => switch (result) {
  Written(:final value) => value,
  Rejected(:final refusal) => throw StateError('unexpected $refusal'),
};

/// The kind of the refusal of [result], or null when it succeeded.
RefusalKind? refusalKind(WriteResult<Object?> result) => switch (result) {
  Written() => null,
  Rejected(:final refusal) => refusal.kind,
};

/// The proof the tests step past the owner filter with.
const System testSystem = System.trusted('tests');

/// Opens a test database for the tests of this file, migrates the shop
/// tables into it, and empties them before each test, [alice] and [bob]
/// written as customers.
void useShopDatabase() {
  setUpAll(() async {
    Logger.configure(sink: LogRecorder().call);
    await TestDatabase.open();
    ColumnKeys.use('k1:${base64.encode(List.filled(32, 7))}');
    SearchKey.use(base64.encode(List.filled(32, 9)));
    Migrations.register(
      'test',
      shopMigrations,
      tables: [
        customerTable.schema,
        orderTable.schema,
        noteTable.schema,
        orderLineTable.schema,
        teamTable.schema,
        teamMemberTable.schema,
        documentTable.schema,
        articleTable.schema,
        announcementTable.schema,
        favoriteTable.schema,
        noteTagTable.schema,
        favoriteNoteTable.schema,
        bookingTable.schema,
        orderTotalTable.schema,
        orderCountTable.schema,
      ],
    );
    await Postgres.migrate();
  });

  tearDownAll(() async {
    await TestDatabase.close();
    Migrations.reset();
    Logger.reset();
  });

  setUp(() async {
    await Postgres.unscopedSql(
      testSystem,
      'TRUNCATE customers, orders, notes, order_lines, teams, team_members, '
      'documents, articles, announcements, favorites, note_tags, favorite_notes, bookings',
    );
    ok(
      await customerTable.insertAll([
        CustomerDraft(id: alice),
        CustomerDraft(id: bob),
      ]),
    );
  });
}
