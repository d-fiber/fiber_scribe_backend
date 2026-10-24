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

import 'package:engine/services.dart';
import 'package:scribe/src/clients/postgres/connection/transaction.dart';
import 'package:scribe/src/clients/postgres/errors/sql_state.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/errors/refusal.dart';

/// The logger of the package, whose lines carry the scope `database`.
const Logger _log = Logger('database');

/// The translation of a failed write into the refusal a caller can act on.
///
/// A write either reached Postgres and was refused, a constraint said no,
/// which is a `conflict` that retrying will not change; or it did not reach
/// Postgres at all, which is `unavailable`. Anything else is a bug and is
/// thrown on. The constraint is logged, never sent to the client.
///
/// A duplicate email or a missing parent row is an answer for the caller, a
/// `409`, not a crash with the name of a constraint in the response, and a
/// database that does not answer is a `503` the client may retry. Without
/// this class every write of every table would repeat the same translation
/// of Postgres error codes.
///
/// Each Postgres error code gives one refusal:
///
/// | Code | Refusal |
/// | --- | --- |
/// | `23xxx`, a constraint | `conflict`, the constraint logged |
/// | `22003`, a number out of range | `invalid` |
/// | another `22xxx`, a value its column cannot read | `invalid`, the code logged |
/// | `21000`, one row written twice by one statement | `invalid` |
/// | `42501`, refused by row-level security | `denied`, logged |
/// | `57014`, a statement past its timeout, a database out of reach | `unavailable`, logged |
///
/// Any other server error is thrown on. A [Refusal] that [capture]'s write
/// throws, such as the one of a condition holding NUL, is answered as
/// it is.
///
/// `21000` comes from a list of rows that holds one key twice, which an
/// upsert cannot replace twice in one statement: the list is the caller's,
/// so the refusal is too. The statements of a table read no subquery that
/// could answer more than one row where one is expected, the other cause of
/// the code.
///
/// A value of class `22` comes from the caller far more often than from
/// the code: NUL in a text, which no text or `jsonb` column stores
/// (`22P05`), a key that is not a uuid (`22P02`), a date out of range. As
/// an error it would answer a `500` and write an error line on every such
/// request, with the value in the message of Postgres; as a refusal it is a
/// `400` that names no value, and the log line carries only the code.
///
/// The writes of a table session wrap their statement in [capture]:
///
/// ```dart
/// final result = await WriteFailure.capture('orders', () => execute(statement));
/// ```
abstract final class WriteFailure {
  /// Runs [write], and turns its failure into a [Rejected].
  ///
  /// Inside a transaction, [write] runs under a savepoint
  /// (`ZoneTransaction.guarded`): Postgres aborts a transaction at the first
  /// error of a statement, so without one a write answered as refused would
  /// leave every statement after it refused, and the commit with them. The
  /// refused write is undone alone, and the transaction goes on. An error
  /// thrown on, one that is not a refusal, aborts the transaction as it
  /// would without a savepoint.
  ///
  /// [table] names the table in the log lines, never in the refusal sent to
  /// the client.
  static Future<WriteResult<T>> capture<T>(
    String table,
    Future<T> Function() write,
  ) async {
    try {
      return Written(await ZoneTransaction.guarded(write, refuses: _refuses));
    } on PostgresServerError catch (error) {
      final state = SqlState.of(error);
      if (state.isIntegrityViolation) {
        _log.warning(
          'write refused by a constraint',
          fields: {
            'table': table,
            'code': error.code,
            'constraint': error.constraintName,
          },
        );
        return Rejected(Refusal.conflict(_conflictMessage(state)));
      }
      if (state == SqlState.numericOutOfRange) {
        return const Rejected(
          Refusal.invalid('a value falls outside the range of its column'),
        );
      }
      if (state == SqlState.cardinalityViolation) {
        return const Rejected(
          Refusal.invalid('the same row is written twice in one write'),
        );
      }
      if (state.isDataException) {
        _log.warning(
          'write refused for a value its column cannot read',
          fields: {'table': table, 'code': error.code},
        );
        return const Rejected(
          Refusal.invalid('a value cannot be read in the type of its column'),
        );
      }
      if (state == SqlState.queryCanceled) return _unavailable(table, error);
      if (state == SqlState.insufficientPrivilege) {
        _log.warning(
          'write refused by row-level security',
          fields: {'table': table},
        );
        return const Rejected(
          Refusal.denied('the row belongs to a group the caller is not in'),
        );
      }
      rethrow;
    } on Refusal catch (refusal) {
      return Rejected(refusal);
    } on PostgresUnavailable catch (error) {
      return _unavailable(table, error);
    } on TimeoutException catch (error) {
      return _unavailable(table, error);
    }
  }

  /// Whether [capture] answers [error] as a refusal, rather than throwing
  /// it on: a constraint, a value its column cannot read, a row written
  /// twice, or row-level security.
  static bool _refuses(PostgresServerError error) {
    final state = SqlState.of(error);
    return state.isIntegrityViolation ||
        state.isDataException ||
        state == SqlState.cardinalityViolation ||
        state == SqlState.insufficientPrivilege;
  }

  /// The message of the conflict for [state], a sentence the client may
  /// read, which names no constraint and no column.
  static String _conflictMessage(SqlState state) => switch (state) {
    SqlState.uniqueViolation =>
      'a row with the same unique values already exists',
    SqlState.foreignKeyViolation =>
      'a row it refers to does not exist, or is still referred to',
    SqlState.notNullViolation => 'a required value is missing',
    SqlState.checkViolation => 'a value breaks a rule of the table',
    _ => 'the write breaks a rule of the table',
  };

  /// The refusal of a write that did not reach Postgres, logged as an error
  /// with [table] and the text of [error].
  static Rejected<T> _unavailable<T>(String table, Object error) {
    _log.error(
      'database did not answer a write',
      fields: {'table': table, 'reason': '$error'},
    );
    return const Rejected(Refusal.unavailable('the database did not answer'));
  }
}
