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

part of 'query.dart';

/// The many-to-many relation a [HasMany] of join rows leads to.
///
/// A join table, the favorites between customers and articles, holds
/// pairs no screen wants to show; what a customer wants is the articles.
/// Nothing more is generated for it: [through] composes the [HasMany] of
/// the join rows with the [BelongsTo] each join row has.
///
/// It is available on a [HasMany] whose entries are still plain rows, so
/// before any `include` on it, and the relation it answers is a [Through].
///
/// [through] takes the row each join row references.
///
/// ```dart
/// final rows = await customerTable.all
///     .include((o) => o.favorites.through((f) => f.article))
///     .get();
/// final (customer, articles) = rows.first; // Customer, List<Article>
/// ```
extension HasManyThrough<
  PW extends Where<PW>,
  P extends JsonModel,
  J extends JsonModel,
  JW extends Where<JW>
>
    on HasMany<PW, P, J, JW, J> {
  /// The rows [target] names from each join row of this relation, the
  /// many-to-many relation through the join table.
  ///
  /// A `where` on this relation before `through` keeps only the join rows
  /// that meet it; a join row whose target cannot be read is left out.
  Through<PW, P, J, T> through<T>(
    RelationLink<JW, J, T?> Function(JW j) target,
  ) => Through._(this, target(_table.columns()));
}

/// The relations a [HasMany] of plain rows includes in each row.
///
/// A relation read with a query often has relations of its own to read,
/// the product of each line of an order. Nesting them keeps one query per
/// level instead of one per row.
///
/// It is available on a [HasMany] whose entries are still plain rows. Its
/// entries become `(row, loaded)`, and [HasManyAnd] adds a second relation
/// to the same rows.
///
/// `include` names a relation of the related rows.
///
/// ```dart
/// final rows = await orderTable.all
///     .include((o) => o.orderLines.include((l) => l.order))
///     .get();
/// final (order, lines) = rows.first;
/// final (line, sameOrder) = lines.first; // OrderLine, Order?
/// ```
extension HasManyInclude<
  PW extends Where<PW>,
  P extends JsonModel,
  C extends JsonModel,
  CW extends Where<CW>
>
    on HasMany<PW, P, C, CW, C> {
  /// This relation, each row read with what [link] loads for it:
  /// `(row, loaded)`.
  HasMany<PW, P, C, CW, (C, X)> include<X>(
    RelationLink<CW, C, X> Function(CW c) link,
  ) => _shaped(_With1<C, X>(link(_table.columns())));
}

/// The second relation a [HasMany] includes in each row.
///
/// A related row may need two relations read with it, and a second
/// `include` would replace the first.
///
/// It is available once a [HasMany] includes one relation. Its entries
/// become `(row, first, second)`, and [HasManyAndMore] adds a third.
///
/// `and` follows `include` in the chain.
///
/// ```dart
/// final rows = await customerTable.all
///     .include((c) => c.orders.include((o) => o.orderLines).and((o) => o.notes))
///     .get();
/// final (customer, orders) = rows.first;
/// final (order, lines, notes) = orders.first;
/// ```
extension HasManyAnd<
  PW extends Where<PW>,
  P extends JsonModel,
  C extends JsonModel,
  CW extends Where<CW>,
  X
>
    on HasMany<PW, P, C, CW, (C, X)> {
  /// This relation, each row read with what [link] loads for it as well:
  /// `(row, first, second)`.
  HasMany<PW, P, C, CW, (C, X, Y)> and<Y>(
    RelationLink<CW, C, Y> Function(CW c) link,
  ) => _shaped(_shape.withSecond(link(_table.columns())));
}

/// The third relation a [HasMany] includes in each row.
///
/// A row may need a third relation read with it. The entries stay
/// positional records, which the generic code composes at any depth
/// without a record type generated per combination of relations.
///
/// It is available once a [HasMany] includes two relations. Its entries
/// become `(row, first, second, third)`, and there is no fourth.
///
/// A second `and` follows the first in the chain.
///
/// ```dart
/// final rows = await customerTable.all
///     .include((c) => c.orders
///         .include((o) => o.orderLines)
///         .and((o) => o.notes)
///         .and((o) => o.orderLines.count))
///     .get();
/// ```
extension HasManyAndMore<
  PW extends Where<PW>,
  P extends JsonModel,
  C extends JsonModel,
  CW extends Where<CW>,
  X,
  Y
>
    on HasMany<PW, P, C, CW, (C, X, Y)> {
  /// This relation, each row read with what [link] loads for it as well:
  /// `(row, first, second, third)`.
  HasMany<PW, P, C, CW, (C, X, Y, Z)> and<Z>(
    RelationLink<CW, C, Z> Function(CW c) link,
  ) => _shaped(_shape.withThird(link(_table.columns())));
}

/// The relations a [BelongsTo] of a plain row includes in it.
///
/// The row a key names often has relations of its own to read, the notes
/// of the order of a line. Nesting them keeps one query per level instead
/// of one per row.
///
/// It is available on a [BelongsTo] whose entry is still a plain row. Its
/// entry becomes `(row, loaded)`, or null when the row cannot be read, and
/// [BelongsToAnd] adds a second relation.
///
/// `include` names a relation of the referenced row.
///
/// ```dart
/// final rows = await orderLineTable.all
///     .include((l) => l.order.include((o) => o.notes))
///     .get();
/// final (line, order) = rows.first; // OrderLine, (Order, List<Note>)?
/// ```
extension BelongsToInclude<
  PW extends Where<PW>,
  P extends JsonModel,
  C extends JsonModel,
  CW extends Where<CW>
>
    on BelongsTo<PW, P, C, CW, C> {
  /// This relation, its row read with what [link] loads for it:
  /// `(row, loaded)`.
  BelongsTo<PW, P, C, CW, (C, X)> include<X>(
    RelationLink<CW, C, X> Function(CW c) link,
  ) => _shaped(_With1<C, X>(link(_table.columns())));
}

/// The second relation a [BelongsTo] includes in its row.
///
/// A referenced row may need two relations read with it, and a second
/// `include` would replace the first.
///
/// It is available once a [BelongsTo] includes one relation. Its entry
/// becomes `(row, first, second)`, and [BelongsToAndMore] adds a third.
///
/// `and` follows `include` in the chain.
///
/// ```dart
/// final rows = await orderLineTable.all
///     .include((l) => l.order.include((o) => o.notes).and((o) => o.orderLines))
///     .get();
/// ```
extension BelongsToAnd<
  PW extends Where<PW>,
  P extends JsonModel,
  C extends JsonModel,
  CW extends Where<CW>,
  X
>
    on BelongsTo<PW, P, C, CW, (C, X)> {
  /// This relation, its row read with what [link] loads for it as well:
  /// `(row, first, second)`.
  BelongsTo<PW, P, C, CW, (C, X, Y)> and<Y>(
    RelationLink<CW, C, Y> Function(CW c) link,
  ) => _shaped(_shape.withSecond(link(_table.columns())));
}

/// The third relation a [BelongsTo] includes in its row.
///
/// A row may need a third relation read with it. The entries stay
/// positional records, which the generic code composes at any depth
/// without a record type generated per combination of relations.
///
/// It is available once a [BelongsTo] includes two relations. Its entry
/// becomes `(row, first, second, third)`, and there is no fourth.
///
/// A second `and` follows the first in the chain.
///
/// ```dart
/// final rows = await orderLineTable.all
///     .include((l) => l.order
///         .include((o) => o.notes)
///         .and((o) => o.orderLines)
///         .and((o) => o.orderLines.count))
///     .get();
/// ```
extension BelongsToAndMore<
  PW extends Where<PW>,
  P extends JsonModel,
  C extends JsonModel,
  CW extends Where<CW>,
  X,
  Y
>
    on BelongsTo<PW, P, C, CW, (C, X, Y)> {
  /// This relation, its row read with what [link] loads for it as well:
  /// `(row, first, second, third)`.
  BelongsTo<PW, P, C, CW, (C, X, Y, Z)> and<Z>(
    RelationLink<CW, C, Z> Function(CW c) link,
  ) => _shaped(_shape.withThird(link(_table.columns())));
}
