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

part of '../runtime.dart';

/// The base of a class answering `GET` with a list read page by page, as
/// a [CursorPage] of [T].
///
/// A list that grows cannot be sent whole, and a page by offset repeats or
/// skips rows when rows are added meanwhile. A [Pagination] route reads
/// its page by cursor: scribe reads `?after=` and `?size=` before [call]
/// runs, refuses with a 400 a size outside 1 to [maxSize], a cursor too
/// long to be one of ours or a query that is not UTF-8 once decoded, and hands the checked [CursorRequest] in
/// [PaginationContext.page]. [call] returns the page, typically from
/// `pageAfter` of a table query, and scribe writes it as JSON:
///
/// ```json
/// {"items": [...], "pagination": {"next": "eyJ..."}}
/// ```
///
/// `next` is null on the last page; the client asks for the following one
/// with `?after=<next>`. Each item goes through `jsonEncode`, so a model
/// with `toJson` is written as itself. A [Refusal] thrown from [call]
/// answers like any route's.
///
/// ```dart
/// // backend/lib/todos/index.dart, GET /todos?size=20&after=...
/// class TodoList extends Pagination<Todo> {
///   @override
///   Future<CursorPage<Todo>> call(PaginationContext context) {
///     return Database.todos.all.order((t) => t.createdAt).pageAfter(context.page);
///   }
/// }
/// ```
abstract class Pagination<T> extends Endpoint<void> {
  /// A paginated endpoint.
  const Pagination();

  @override
  HttpMethod get method => HttpMethod.get;

  /// How many items a page holds when the client sends no `size`, twenty
  /// unless a route overrides it.
  int get defaultSize => 20;

  /// The largest `size` a client may ask for, a hundred unless a route
  /// overrides it; a larger one is refused with a 400.
  int get maxSize => 100;

  /// The page [PaginationContext.page] asks for, in the order the route
  /// chooses.
  FutureOr<CursorPage<T>> call(PaginationContext context);

  /// Reads the page the query asks for, then answers with the page [call]
  /// returns, as JSON.
  @override
  Future<Result> _run(RequestContext context) async {
    final request = CursorRequest.fromQuery(
      _queryOf(context.request),
      defaultSize: defaultSize,
      maxSize: maxSize,
    );
    final page = await call(PaginationContext(context, request));
    return Ok(page.toJson((item) => item));
  }
}
