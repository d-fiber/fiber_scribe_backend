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

/// The reads of changed rows under the rights of the callers that follow
/// them, gathered into one transaction.
library;

import 'dart:async';

import 'package:meta/meta.dart';
import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/types/scope/caller.dart';
import 'package:scribe/src/types/scope/request_scope.dart';

/// The reads a change of a realtime table asks for, one per caller that
/// follows it, run together in one transaction.
///
/// Each caller of a socket reads the row as its own request would, past
/// its owner filter, its groups and the row-level security of Postgres,
/// so an event never shows a row its follower may not read. A change
/// followed by a hundred callers costs a hundred reads; run one by one,
/// each would open its own transaction to set the scope of its caller,
/// three round trips. Gathered in the turn of the event loop that asked for
/// them, they share one `BEGIN` and one `COMMIT`, each statement sending
/// the settings of its own caller first.
///
/// `TableRealtime` asks for the read of each caller once per event, every
/// socket of that caller sharing its answer:
///
/// ```dart
/// final row = await CallerReads.read(caller, () => todoTable.find(id));
/// ```
@internal
abstract final class CallerReads {
  /// The reads asked for in this turn of the event loop, not run yet.
  static final List<_Read<Object?>> _waiting = [];

  /// The key under which two callers read the same rows: the account and
  /// its role, which the owner filter, the groups and the policies read,
  /// or the kind of a caller without an account.
  ///
  /// ```dart
  /// CallerReads.keyOf(const AuthenticatedCaller(id: 'ana', role: 'user'));
  /// // account:ana:user
  /// ```
  static String keyOf(Caller caller) => switch (caller) {
    AuthenticatedCaller(:final id, :final role) => 'account:$id:$role',
    _ => '${caller.runtimeType}',
  };

  /// What [read] answers when run under the rights of [caller], with the
  /// other reads asked for in the same turn.
  ///
  /// Throws what the transaction throws, for each read it held.
  static Future<R> read<R>(Caller caller, Future<R> Function() read) {
    final waiting = _Read<R>(caller, read);
    if (_waiting.isEmpty) Timer.run(_flush);
    _waiting.add(waiting);
    return waiting.done.future;
  }

  /// Runs every read waiting in one transaction, and completes each.
  static Future<void> _flush() async {
    final reads = List.of(_waiting);
    _waiting.clear();
    try {
      await Postgres.transaction(
        () => Future.wait([for (final read in reads) read.run()]),
      );
    } on Object catch (error, stackTrace) {
      for (final read in reads) {
        read.fail(error, stackTrace);
      }
    }
  }
}

/// One read under the rights of a caller, and its answer.
final class _Read<R> {
  /// The read [run] does under the rights of [caller].
  _Read(this.caller, this._body);

  /// The caller whose rights the read runs under.
  final Caller caller;

  /// The read itself.
  final Future<R> Function() _body;

  /// The answer, once the read ran.
  final Completer<R> done = Completer();

  /// Runs the read in a request scope of [caller], and keeps its answer.
  Future<void> run() async {
    final scope = RequestScope(requestId: 'realtime');
    if (caller is! AnonymousCaller) scope.identify(caller);
    final answer = await RequestScope.run(scope, _body);
    if (!done.isCompleted) done.complete(answer);
  }

  /// Fails the read with [error], unless it already answered.
  void fail(Object error, StackTrace stackTrace) {
    if (!done.isCompleted) done.completeError(error, stackTrace);
  }
}
