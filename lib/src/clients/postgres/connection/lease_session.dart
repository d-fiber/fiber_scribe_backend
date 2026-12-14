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

import 'database_session.dart';

/// The connection a transaction holds, seen as a session.
///
/// The statements without values that wait for the next exchange, the
/// `BEGIN`, the settings and the savepoints of the transaction, leave with
/// its first statement in the same round trip ([PostgresLease.execute]),
/// rather than in one round trip of their own before it.
@internal
final class LeaseSession implements DatabaseSession {
  /// The session of [_lease], whose first statement sends [before] just
  /// before it and [after] just after it.
  LeaseSession(this._lease, {String? before, String? after}) : _before = before, _after = after;

  /// The connection lent to the transaction.
  final PostgresLease _lease;

  /// The statements sent just before the next statement, none once sent.
  String? _before;

  /// The statements sent just after the next statement, none once sent.
  String? _after;

  @override
  Future<PostgresAnswer> execute(
    String sql, {
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool simple = false,
    bool describe = false,
    Duration? timeout,
  }) {
    final (before, after) = (_before, _after);
    _before = _after = null;
    return _lease.execute(
      sql,
      parameters: parameters,
      types: types,
      simple: simple,
      describe: describe,
      before: before,
      after: after,
      timeout: timeout,
    );
  }
}
