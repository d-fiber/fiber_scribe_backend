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

import 'package:engine/services.dart';
import 'package:meta/meta.dart';

/// What a statement of scribe runs on: a pool, or the transaction of the
/// current zone.
///
/// Every query, write and raw statement goes through one, so that the
/// transaction of a zone orders its statements while the pool lends a
/// connection to each. `Postgres.session` answers the one in force.
///
/// It is an interface rather than a function so that a call reads as the
/// statement it sends, `session.execute(sql)`, at each of its many places.
///
/// ```dart
/// final answer = await Postgres.session.execute(r'SELECT $1::int AS n', parameters: [1]);
/// answer.single.toColumnMap(); // {n: 1}
/// ```
// ignore: one_member_abstracts
abstract interface class DatabaseSession {
  /// What [sql] answers with [parameters], as
  /// [PostgresPoolHandle.execute] says.
  Future<PostgresAnswer> execute(
    String sql, {
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool simple = false,
    bool describe = false,
    Duration? timeout,
  });
}

/// A pool of connections to one address, whose statements each run on a
/// connection it lends.
///
/// ```dart
/// final pool = DatabasePool(address.openPool());
/// await pool.execute('SELECT 1');
/// ```
final class DatabasePool implements DatabaseSession {
  /// The pool of [_handle].
  DatabasePool(this._handle);

  /// The pool in Rust.
  final PostgresPoolHandle _handle;

  @override
  Future<PostgresAnswer> execute(
    String sql, {
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool simple = false,
    bool describe = false,
    Duration? timeout,
  }) => _handle.execute(
    sql,
    parameters: parameters,
    types: types,
    simple: simple,
    describe: describe,
    timeout: timeout,
  );

  /// A connection of this pool, lent until it is released.
  Future<PostgresLease> lease() => _handle.lease();

  /// The pool in Rust, which runs the migrations.
  @internal
  PostgresPoolHandle get engine => _handle;

  /// Closes the idle connections and refuses every statement after.
  void close() => _handle.close();
}
