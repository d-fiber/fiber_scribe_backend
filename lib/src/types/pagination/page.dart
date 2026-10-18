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
import 'package:scribe/src/types/pagination/page_request.dart';

/// A page of a list, and whether another one follows.
///
/// There is no total: a real count costs a scan of the table, and a caller
/// who pages does not need one. An empty list is a page with no items, never
/// an empty body.
///
/// A page is built from the rows read with [PageRequest.limit], one more
/// than asked.
///
/// ```dart
/// final request = PageRequest(offset: 0, size: 2);
/// final page = Page.of(['a', 'b', 'c'], request);
/// page.items; // ['a', 'b']
/// page.hasMore; // true
/// ```
@immutable
final class Page<T> {
  /// The page of [items] at [offset], [size] asked for.
  const Page._(this.items, this.offset, this.size, {required this.hasMore});

  /// The page for [request] that has nothing in it.
  factory Page.empty(PageRequest request) => Page._(
    List<T>.unmodifiable(const []),
    request.offset,
    request.size,
    hasMore: false,
  );

  /// The page for [request] made of [rows], read with [PageRequest.limit].
  ///
  /// When [rows] holds the extra row, it is dropped and [hasMore] is true.
  factory Page.of(List<T> rows, PageRequest request) {
    final hasMore = rows.length > request.size;
    final items = hasMore ? rows.sublist(0, request.size) : rows;
    return Page._(
      List<T>.unmodifiable(items),
      request.offset,
      request.size,
      hasMore: hasMore,
    );
  }

  /// The rows of this page, at most [size] of them.
  final List<T> items;

  /// How many rows come before this page.
  final int offset;

  /// How many rows were asked for.
  final int size;

  /// Whether a page follows this one.
  final bool hasMore;

  /// This page with each item turned by [convert], the same position and
  /// the same answer to [hasMore].
  Page<U> map<U>(U Function(T item) convert) => Page._(
    List<U>.unmodifiable(items.map(convert)),
    offset,
    size,
    hasMore: hasMore,
  );

  /// The page as it goes on the wire, each item turned by [item].
  Map<String, Object?> toJson(Object? Function(T value) item) => {
    'items': items.map(item).toList(),
    'pagination': {'offset': offset, 'size': size, 'has_more': hasMore},
  };
}
