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
import 'dart:math';

import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/types/scope/system.dart';

/// A real Postgres for tests, in a schema of its own, dropped afterwards.
///
/// A double of Postgres would not run the row-level security, the
/// triggers or the constraints the tests are there to prove, and a shared
/// schema would let parallel test files see, and break, each other's rows.
///
/// [open] reads `DATABASE_TEST_URL`, creates a schema with a random name
/// such as `test_1x9k2a`, and opens [Postgres] on it, and [close] drops it
/// with everything in it. A test file that needs the database fails, rather
/// than skips, when the variable is missing: a skipped test reads as a
/// passing one. The schema starts empty, so a file applies its migrations
/// with `Postgres.migrate` after [open].
///
/// A test file opens it once and closes it at the end, and wraps a test in
/// [rolledBack] to keep its rows from the next one:
///
/// ```dart
/// setUpAll(TestDatabase.open);
/// tearDownAll(TestDatabase.close);
/// ```
abstract final class TestDatabase {
  /// The name of the schema [open] created, null before [open] and after
  /// [close].
  static String? _schema;

  /// The schema of the open test database.
  ///
  /// Throws a [StateError] before [open].
  static String get schema =>
      _schema ?? (throw StateError('TestDatabase.open was not called.'));

  /// Creates a fresh schema, opens [Postgres] on it, with a replica on the
  /// same database when [withReplica], for the reads that ask for one.
  ///
  /// `DATABASE_TEST_DIRECT_URL` is the address of Postgres itself, for a
  /// `DATABASE_TEST_URL` that names a pooler with `pooler=transaction`.
  ///
  /// Throws a [StateError] that says what to set when `DATABASE_TEST_URL`
  /// is not set.
  static Future<void> open({bool withReplica = false}) async {
    final url = Platform.environment['DATABASE_TEST_URL'];
    if (url == null || url.isEmpty) {
      throw StateError(
        'DATABASE_TEST_URL is not set. Set it to the address of a Postgres '
        'for tests, such as '
        'postgres://app:secret@127.0.0.1:5432/app?sslmode=disable',
      );
    }
    final schema = 'test_${Random.secure().nextInt(1 << 32).toRadixString(36)}';
    final direct = Platform.environment['DATABASE_TEST_DIRECT_URL'];
    await Postgres.open(url, directUrl: direct);
    await _shareExtensions();
    await Postgres.unscopedSql(
      _system,
      'CREATE SCHEMA ${SqlIdentifier.quote(schema)}',
    );
    await Postgres.close();
    String inSchema(String address) =>
        '$address${address.contains('?') ? '&' : '?'}schema=$schema';
    final scoped = inSchema(url);
    await Postgres.open(
      scoped,
      readUrl: withReplica ? scoped : null,
      directUrl: direct == null ? null : inSchema(direct),
    );
    _schema = schema;
  }

  /// The schema that holds the extensions the models ask for, shared by
  /// every test file.
  static const String extensionSchema = 'fiber_test_extensions';

  /// Installs `btree_gist`, which an exclusion rule asks for, in
  /// [extensionSchema] when the database does not have it yet.
  ///
  /// An extension is installed once per database, in the first schema of
  /// the search path, so `CREATE EXTENSION IF NOT EXISTS` run by the models
  /// would put it in the schema of whichever file migrates first: dropping
  /// that schema would then take the exclusion rules of the other files
  /// along, and deadlock against their own drops. Files open at the same
  /// time, so an advisory lock lets one of them install it.
  static Future<void> _shareExtensions() => Postgres.transaction(() async {
    await Postgres.unscopedSql(
      _system,
      r'SELECT pg_advisory_xact_lock(hashtext($1))',
      [extensionSchema],
    );
    final installed = await Postgres.unscopedSql(
      _system,
      "SELECT 1 FROM pg_extension WHERE extname = 'btree_gist'",
    );
    if (installed.isNotEmpty) return;
    final schema = SqlIdentifier.quote(extensionSchema);
    await Postgres.unscopedSql(
      _system,
      'CREATE SCHEMA IF NOT EXISTS $schema',
    );
    await Postgres.unscopedSql(
      _system,
      'CREATE EXTENSION btree_gist SCHEMA $schema',
    );
  });

  /// Runs [body] in a transaction that is rolled back once it is done, and
  /// answers what [body] answered.
  ///
  /// Every row [body] writes is gone afterwards, which isolates the tests
  /// of a file without truncating tables between them. A
  /// `Postgres.transaction` inside joins this one; a `Postgres.serializable`
  /// inside throws, since the isolation of an open transaction cannot
  /// change.
  ///
  /// ```dart
  /// test('ships an order', () => TestDatabase.rolledBack(() async {
  ///   final order = await orderTable.insert(OrderDraft.sample());
  ///   expect(order.shipped, isFalse);
  /// }));
  /// ```
  static Future<T> rolledBack<T>(Future<T> Function() body) async {
    late T result;
    try {
      await Postgres.transaction(() async {
        result = await body();
        throw const _RollBack();
      });
    } on _RollBack {
      return result;
    }
  }

  /// Drops the schema and closes [Postgres], so that the next file starts
  /// from nothing.
  ///
  /// Does nothing when [open] was not called.
  static Future<void> close() async {
    final schema = _schema;
    if (schema == null) return;
    await Postgres.unscopedSql(
      _system,
      'DROP SCHEMA ${SqlIdentifier.quote(schema)} CASCADE',
    );
    await Postgres.close();
    _schema = null;
  }
}

/// The proof the harness creates and drops its schemas with.
const System _system = System.trusted('tests');

/// Thrown at the end of the body of `rolledBack`, to roll its transaction
/// back.
final class _RollBack implements Exception {
  /// The signal of a transaction to roll back.
  const _RollBack();
}
