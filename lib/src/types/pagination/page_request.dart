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

/// Which slice of a list a caller asks for.
///
/// A page is read one row longer than [size]: the extra row says there is a
/// page after this one, and is dropped before sending. That saves a second
/// query, a count or an empty page, to know whether there is more.
///
/// Postgres reads and throws away every row before [offset], so the offset
/// is bounded by [defaultMaxOffset] unless a route says otherwise: a caller
/// cannot make one request scan a whole table. A list read further than
/// that is read by cursor, with `CursorRequest`.
///
/// ```dart
/// PageRequest.fromQuery({'offset': '40', 'size': '20'}); // the third page of twenty
/// PageRequest(offset: 100000000, size: 20); // throws a Refusal
/// ```
@immutable
final class PageRequest {
  /// A request for [size] rows starting after [offset] rows.
  ///
  /// Throws an `invalid` [Refusal] when [offset] is outside 0 to
  /// [maxOffset] or [size] is outside 1 to [maxSize].
  factory PageRequest({
    required int offset,
    required int size,
    int maxSize = defaultMaxSize,
    int maxOffset = defaultMaxOffset,
  }) {
    if (offset < 0) {
      throw const Refusal.invalid('offset is negative', field: 'offset');
    }
    if (offset > maxOffset) {
      throw Refusal.invalid(
        'offset must be at most $maxOffset',
        field: 'offset',
      );
    }
    checkPageSize(size, maxSize);
    return PageRequest._(offset, size);
  }

  /// A request read from the `offset` and `size` query parameters.
  ///
  /// A missing parameter takes its default; a parameter that is not a
  /// number, or is out of the bounds of [PageRequest.new], is refused.
  factory PageRequest.fromQuery(
    Map<String, String> query, {
    int defaultSize = 20,
    int maxSize = defaultMaxSize,
    int maxOffset = defaultMaxOffset,
  }) {
    return PageRequest(
      offset: readQueryNumber(query, 'offset', 0),
      size: readQueryNumber(query, 'size', defaultSize),
      maxSize: maxSize,
      maxOffset: maxOffset,
    );
  }

  /// A request already checked against its bounds.
  const PageRequest._(this.offset, this.size);

  /// The largest page a caller may ask for unless a route says otherwise.
  static const int defaultMaxSize = 100;

  /// The largest offset a caller may ask for unless a route says otherwise,
  /// ten thousand rows: past it, the rows Postgres skips cost more than the
  /// page it sends.
  static const int defaultMaxOffset = 10000;

  /// How many rows come before the page.
  final int offset;

  /// How many rows the page holds at most.
  final int size;

  /// How many rows to read: one more than [size].
  int get limit => size + 1;
}
