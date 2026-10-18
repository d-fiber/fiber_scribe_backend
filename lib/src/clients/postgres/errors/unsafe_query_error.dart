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

import 'package:scribe/src/types/errors/programming_error.dart';

/// A read that found more rows than a list holds.
///
/// A `get()` without a limit works on a table of ten rows in
/// development and loads a million into memory in production. A read without
/// a limit asks for one row more than `QueryBase.maxRows`, a thousand, and
/// throws when it gets it, rather than answer part of the list without
/// saying so.
///
/// It is a [ProgrammingError], which fails the request. The fix is in the
/// code, which reads a bounded list with `limit(...)` or pages through it
/// with `page(...)`:
///
/// ```dart
/// await orderTable.all.get(); // throws past 1000 orders
/// await orderTable.all.limit(50).get(); // at most 50
/// ```
final class UnsafeQueryError extends ProgrammingError {
  /// An error for a read of [table] that found more than [limit] rows.
  UnsafeQueryError.tooManyRows(String table, int limit)
    : super(
        'A read of $table found more than $limit rows.\n'
        'Add limit(...) or read it with page(...).',
      );
}
