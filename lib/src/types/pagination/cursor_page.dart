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

import 'package:meta/meta.dart';
import 'package:scribe/src/types/errors/refusal.dart';
import 'package:scribe/src/types/pagination/query_number.dart';

/// Which page of a list a caller asks for: the [size] rows that come after
/// the row [after] names, or the first ones.
///
/// [after] is the cursor the previous page gave, opaque to the caller. Unlike
/// an offset, it stays on its row when rows are added before it, so a page
/// neither repeats nor skips a row, and reading it costs the same at the
/// thousandth page as at the first.
@immutable
final class CursorRequest {
  /// A request for [size] rows after the cursor [after], or the first ones.
  ///
  /// Throws a [Refusal] when [size] is outside 1 to [maxSize], or [after] is
  /// longer than any cursor this server gives.
  factory CursorRequest({
    required int size,
    String? after,
    int maxSize = 100,
  }) {
    checkPageSize(size, maxSize);
    if (after != null && after.length > 4096) {
      throw const Refusal.invalid(
        'the cursor is not one of ours',
        field: 'after',
      );
    }
    return CursorRequest._(after == null || after.isEmpty ? null : after, size);
  }

  /// A request read from the `after` and `size` query parameters.
  ///
  /// A missing `size` takes [defaultSize]; one that is not a number, or is
  /// out of the bounds of [CursorRequest.new], is refused.
  ///
  /// ```dart
  /// CursorRequest.fromQuery({'after': next, 'size': '50'});
  /// ```
  factory CursorRequest.fromQuery(
    Map<String, String> query, {
    int defaultSize = 20,
    int maxSize = 100,
  }) {
    return CursorRequest(
      after: query['after'],
      size: readQueryNumber(query, 'size', defaultSize),
      maxSize: maxSize,
    );
  }

  /// A request already checked, with an empty cursor turned into null.
  const CursorRequest._(this.after, this.size);

  /// The cursor of the last row of the previous page, or null for the first.
  final String? after;

  /// How many rows are asked for.
  final int size;
}

/// A page of a list read by cursor, and the cursor of the next one.
@immutable
final class CursorPage<T> {
  /// The page of [items], followed by the page after [next], or the last
  /// one when [next] is null.
  const CursorPage(this.items, this.next);

  /// The rows of this page.
  final List<T> items;

  /// The cursor to ask for the next page with, or null after the last.
  final String? next;

  /// This page with each item turned by [convert], the same cursor kept.
  CursorPage<U> map<U>(U Function(T item) convert) =>
      CursorPage(List<U>.unmodifiable(items.map(convert)), next);

  /// The page as it goes on the wire, each item turned by [item].
  Map<String, Object?> toJson(Object? Function(T value) item) => {
    'items': items.map(item).toList(),
    'pagination': {'next': next},
  };
}
