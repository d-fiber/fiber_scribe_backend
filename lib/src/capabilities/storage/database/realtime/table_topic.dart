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

/// The topic of a table sent in realtime, with the condition its rows meet.
library;

import 'package:scribe/src/capabilities/shared/realtime/topic.dart';
import 'package:scribe/src/clients/postgres/table/field/field.dart';

/// A topic of a table declared `..realtime()`, which may keep to the rows
/// a condition of the table holds for.
///
/// A client that shows the open tasks of a list would otherwise receive
/// every change of the list and sort them itself, and a page of urgent
/// tasks would receive the rest too. A topic narrowed by [where] sends a
/// socket only the changes of the rows its condition keeps, written with
/// the same fields as a query of the table and checked by Postgres when
/// the row is read again for the event: a row that enters the condition
/// arrives as created or updated, one that leaves it as `left`, with its
/// key alone. The topic is still the one the bus carries, `todos` or
/// `todos:<key>`, so the condition costs a read of the row on the
/// instances of its followers, never a channel of its own.
///
/// The generated `topic` of a table gives one, which a `Subscription`
/// narrows:
///
/// ```dart
/// List<Topic> send(SendContext context) => [
///   Database.todos.topic().where((o) => o.done.eq(false).priority.gte(2)),
/// ];
/// ```
final class TableTopic<W extends Where<W>> extends Topic {
  /// The topic named [name], of the rows whose key is [key] when given,
  /// whose conditions are written on a fresh [W] from [columns].
  TableTopic(super.name, super.key, {required W Function() columns})
    : _columns = columns,
      filter = null;

  /// The topic [of] narrowed by [filter].
  TableTopic._narrowed(TableTopic<W> of, this.filter)
    : _columns = of._columns,
      super(of.name, of.key);

  /// What gives a fresh [W] to write a condition on.
  final W Function() _columns;

  /// The condition the rows of this topic meet, or null for every row.
  final Filter<W>? filter;

  /// This topic, kept to the rows [filter] holds for as well as those of
  /// the condition before.
  ///
  /// Throws an [ArgumentError] when [filter] holds no condition, which
  /// would read as keeping every row.
  TableTopic<W> where(Filter<W> filter) {
    if (filter(_columns()).conditions.isEmpty) {
      throw ArgumentError('A where holds at least one condition.');
    }
    final before = this.filter;
    return TableTopic._narrowed(
      this,
      before == null ? filter : (o) => filter(before(o)),
    );
  }
}
