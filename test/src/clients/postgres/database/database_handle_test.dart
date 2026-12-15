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

import 'dart:io';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';
import '../../../support/clients.dart';

const String _deadReplica = 'postgres://nobody:nothing@127.0.0.1:1/none?sslmode=disable&connect_timeout_ms=1000';

String get _url => Platform.environment['DATABASE_TEST_URL']!;

void main() {
  setUp(() => Logger.configure(sink: LogRecorder().call));

  tearDown(() async {
    await Postgres.close();
    Logger.reset();
  });

  test('stays ready after a close and an open without the replica', () async {
    await Postgres.open(_url, readUrl: _url);
    await Postgres.close();
    await Postgres.open(_url);
    final rows = await Postgres.unscopedSql(
      const System.trusted('test:handle'),
      'SELECT 1 AS one',
    );
    expect(rows.single.get(const Column<int>('one')), 1);
  });

  test('closes the pools it opened when the replica does not answer', () async {
    await expectLater(
      Postgres.open(
        '$_url&pooler=transaction',
        directUrl: _url,
        readUrl: _deadReplica,
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      () => Postgres.differences(const []),
      throwsA(isA<BindingError>()),
      reason: 'the direct pool opened before the replica failed is closed',
    );
  });

  test('refuses its members before it opens and after it closes', () async {
    await expectLater(
      () => Postgres.differences(const []),
      throwsA(isA<BindingError>()),
    );
    await TestDatabase.open();
    expect(await Postgres.differences(const []), isEmpty);
    await TestDatabase.close();
    await expectLater(
      () => Postgres.differences(const []),
      throwsA(isA<BindingError>()),
    );
  });
}
