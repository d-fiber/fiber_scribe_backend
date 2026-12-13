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

import 'package:engine/kit.dart' as kit;
import 'package:scribe/src/types/errors/refusal.dart';

/// The whole number the query parameter [name] holds, or [fallback] when it
/// is absent or empty.
///
/// `PageRequest.fromQuery` and `CursorRequest.fromQuery` read their
/// numbers this way, so a client gets the same refusal from both.
///
/// Throws a [Refusal] of kind `invalid` on [name] when the value is not a
/// whole number.
///
/// ```dart
/// readQueryNumber({'size': '30'}, 'size', 20); // 30
/// readQueryNumber({}, 'size', 20); // 20
/// ```
int readQueryNumber(Map<String, String> query, String name, int fallback) {
  final raw = query[name];
  if (raw == null || raw.isEmpty) return fallback;
  return kit.wholeNumber(raw) ??
      (throw Refusal.invalid('$name is not a number', field: name));
}

/// Checks that [size] is a page size from 1 to [maxSize].
///
/// Throws a [Refusal] of kind `invalid` on `size` otherwise.
void checkPageSize(int size, int maxSize) {
  if (size < 1 || size > maxSize) {
    throw Refusal.invalid('size must be 1 to $maxSize', field: 'size');
  }
}
