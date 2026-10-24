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

/// What `Postgres.verify` compares between the models and the database.
///
/// A model that the database does not hold fails at its first query, in
/// production, far from its cause. Comparing at start-up stops the server
/// before it serves anything, naming each difference with the SQL that
/// closes it.
///
/// The checks themselves, the queries of the catalog, the temporary copies
/// of each table and what their answers mean, are written by the kit of
/// `scribe/core` (`SchemaVerification`), the same for a project in every
/// language; this library only runs the statements the kit asks for and
/// writes its warnings to the log. Each difference is a
/// [SchemaDifference], what differs and the SQL that closes it when there
/// is one.
///
/// ```dart
/// final found = await differencesOf(pool, Migrations.tables);
/// ```
library;

import 'package:engine/kit.dart'
    show
        SchemaVerification,
        TableSchema,
        VerificationAnswer,
        VerificationDone,
        VerificationGroup,
        VerificationRun,
        VerificationStatement;
import 'package:engine/services.dart';
import 'package:scribe/src/clients/postgres/connection/database_session.dart';
import 'package:scribe/src/clients/postgres/evolution/schema_difference.dart';
import 'package:scribe/src/clients/postgres/protection/encryption/column_keys.dart';
import 'package:scribe/src/clients/postgres/protection/encryption/search_key.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the verification, whose lines carry the scope
/// `database:verify`.
const Logger _log = Logger('database:verify');

/// Each difference between [schemas] and the database [pool] reaches, the
/// role and the keys of the server first, then each table in turn; empty
/// when they match.
///
/// It reads and changes nothing: the copies of a table it writes to
/// compare its rules are temporary, dropped with their transaction. A
/// database that serves the models through a slower path, such as policies
/// that compare the owner as text, is written to the log as a warning
/// rather than named. A failure of a statement outside the transaction of
/// a copy fails the verification.
Future<List<SchemaDifference>> differencesOf(
  DatabasePool pool,
  List<TableSchema> schemas,
) async {
  final verification = SchemaVerification(
    schemas,
    columnKeys: ColumnKeys.configured,
    searchKey: SearchKey.configured,
  );
  var step = verification.next(const []);
  while (step is VerificationRun) {
    final groups = step.groups;
    step = verification.next([
      for (final group in groups) await _answer(pool, group),
    ]);
  }
  final done = step as VerificationDone;
  for (final warning in done.warnings) {
    _log.warning(warning.message, fields: warning.fields);
  }
  return [
    for (final difference in done.differences)
      switch (difference.sql) {
        final sql? => SchemaDifference(difference.what, sql),
        null => SchemaDifference.note(difference.what),
      },
  ];
}

/// The rows of each statement of [group], run on [pool], in a transaction
/// of their own when the group asks for one; null when the server refuses
/// a statement of that transaction.
Future<VerificationAnswer> _answer(
  DatabasePool pool,
  VerificationGroup group,
) async {
  if (!group.transaction) return _rows(pool, group.statements);
  final lease = await pool.lease();
  final session = _Lent(lease);
  var discard = false;
  try {
    await lease.execute('BEGIN', simple: true);
    try {
      return await _rows(session, group.statements);
    } on PostgresServerError {
      return null;
    } finally {
      await lease.execute('ROLLBACK', simple: true);
    }
  } on Object {
    discard = true;
    rethrow;
  } finally {
    await lease.release(discard: discard);
  }
}

/// The connection of a group, seen as a session.
final class _Lent implements DatabaseSession {
  /// The session of [_lease].
  _Lent(this._lease);

  /// The connection lent to the group.
  final PostgresLease _lease;

  @override
  Future<PostgresAnswer> execute(
    String sql, {
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool simple = false,
    bool describe = false,
    Duration? timeout,
  }) => _lease.execute(
    sql,
    parameters: parameters,
    types: types,
    simple: simple,
    describe: describe,
    timeout: timeout,
  );
}

/// The rows of each of [statements], run one after the other on
/// [session], every cell the text the statement selects.
Future<List<List<List<String?>>>> _rows(
  DatabaseSession session,
  List<VerificationStatement> statements,
) async => [
  for (final statement in statements) await _run(session, statement),
];

/// The rows [statement] reads on [session]; none for statements sent by
/// the simple protocol.
Future<List<List<String?>>> _run(
  DatabaseSession session,
  VerificationStatement statement,
) async {
  if (statement.simple) {
    await session.execute(statement.sql, simple: true);
    return const [];
  }
  final answer = await session.execute(
    statement.sql,
    parameters: statement.parameters,
    types: [for (final _ in statement.parameters) PostgresTypes.text],
  );
  return [
    for (final row in answer) [for (final cell in row) cell as String?],
  ];
}
