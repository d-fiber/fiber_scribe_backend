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

import 'package:scribe/src/clients/postgres/reaction/row_change.dart';
import 'package:scribe/src/clients/postgres/reaction/row_operation.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The reactions declared on one table, one at most per operation, and the
/// watchers told of every change.
///
/// A table creates it at its first reaction or watcher, and `Reactions`
/// installs it at `Postgres.migrate`, after which it refuses any reaction
/// or watcher added: the Postgres trigger is written for the operations
/// declared then.
final class TableReactions<T> {
  /// The reactions of the table [table], whose rows [read] reads.
  TableReactions(this.table, this.read);

  /// The name of the table watched.
  final String table;

  /// What reads a row of the table, as `to_jsonb` writes it, into its
  /// model.
  final T Function(Map<String, Object?> json) read;

  /// The reaction declared to each operation, which receives the change of
  /// that operation's own type.
  final Map<RowOperation, FutureOr<void> Function(RowChange<T> change)>
  _reactions = {};

  /// The watchers, told of every change whatever its operation, beside the
  /// reaction declared to it.
  final List<FutureOr<void> Function(RowChange<T> change)> _watchers = [];

  /// Whether the reactions were installed, after which none is added.
  bool _sealed = false;

  /// Declares [reaction] to each row inserted.
  ///
  /// Throws a [DuplicateDeclarationError] for a second reaction to inserts,
  /// and a [StateError] once installed.
  void onCreated(FutureOr<void> Function(CreatedRow<T> change) reaction) =>
      _declare(
        RowOperation.insert,
        (change) => reaction(change as CreatedRow<T>),
      );

  /// Declares [reaction] to each row updated.
  ///
  /// Throws a [DuplicateDeclarationError] for a second reaction to updates,
  /// and a [StateError] once installed.
  void onUpdated(FutureOr<void> Function(UpdatedRow<T> change) reaction) =>
      _declare(
        RowOperation.update,
        (change) => reaction(change as UpdatedRow<T>),
      );

  /// Declares [reaction] to each row deleted.
  ///
  /// Throws a [DuplicateDeclarationError] for a second reaction to deletes,
  /// and a [StateError] once installed.
  void onDeleted(FutureOr<void> Function(DeletedRow<T> change) reaction) =>
      _declare(
        RowOperation.delete,
        (change) => reaction(change as DeletedRow<T>),
      );

  /// Tells [watcher] of every row inserted, updated or deleted, beside the
  /// reaction declared to each, so that the Postgres trigger records all
  /// three operations.
  ///
  /// A reaction belongs to the project, one per operation, while a watcher
  /// belongs to scribe: the realtime of a table announces each change
  /// through one, and leaves the three reactions free. A watcher that
  /// throws fails the change as a reaction does, so the realtime catches
  /// its own failures.
  ///
  /// Throws a [StateError] once installed.
  void watch(FutureOr<void> Function(RowChange<T> change) watcher) {
    _checkOpen();
    _watchers.add(watcher);
  }

  /// The operations reacted to or watched, which the Postgres trigger
  /// records, in the order of [RowOperation.values].
  Set<RowOperation> get operations => {
    for (final operation in RowOperation.values)
      if (_watchers.isNotEmpty || _reactions.containsKey(operation)) operation,
  };

  /// The operations a reaction of the project is declared to, a part of
  /// [operations]: a change of any other is only watched.
  ///
  /// A watched change is told once and dropped, never tried again, so the
  /// delivery deletes it in the statement that claims it.
  Set<RowOperation> get reacted => {
    for (final operation in RowOperation.values)
      if (_reactions.containsKey(operation)) operation,
  };

  /// Refuses any reaction or watcher added from now on, which Postgres
  /// would not record.
  void seal() => _sealed = true;

  /// Runs the reaction to [operation] and every watcher, together, for the
  /// change numbered [id], made at [at], to the row [before] and [after] as
  /// the outbox holds them.
  ///
  /// Throws the first error of a reaction or a watcher once all of them
  /// finished, and a [StateError] when nothing reacts to [operation].
  Future<void> react(
    RowOperation operation, {
    required int id,
    required DateTime at,
    Map<String, Object?>? before,
    Map<String, Object?>? after,
  }) async {
    final reaction = _reactions[operation];
    if (reaction == null && _watchers.isEmpty) {
      throw StateError(
        'No reaction to ${operation.sql} is declared on $table.',
      );
    }
    final change = switch (operation) {
      RowOperation.insert => CreatedRow(id: id, at: at, row: read(after!)),
      RowOperation.update => UpdatedRow(
        id: id,
        at: at,
        before: read(before!),
        after: read(after!),
      ),
      RowOperation.delete => DeletedRow(id: id, at: at, row: read(before!)),
    };
    await Future.wait([
      if (reaction != null) Future.sync(() => reaction(change)),
      for (final watcher in _watchers) Future.sync(() => watcher(change)),
    ]);
  }

  /// Declares [reaction] to [operation].
  ///
  /// Throws a [StateError] once the reactions are installed, and a
  /// [DuplicateDeclarationError] when a reaction to [operation] exists
  /// already.
  void _declare(
    RowOperation operation,
    FutureOr<void> Function(RowChange<T> change) reaction,
  ) {
    _checkOpen();
    if (_reactions.containsKey(operation)) {
      throw DuplicateDeclarationError(
        'reaction to ${operation.sql} on',
        table,
      );
    }
    _reactions[operation] = reaction;
  }

  /// Throws a [StateError] once the reactions are installed.
  void _checkOpen() {
    if (_sealed) {
      throw StateError(
        'The reactions on $table are installed: declare them before '
        'Postgres.migrate.',
      );
    }
  }
}
