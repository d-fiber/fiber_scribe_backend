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

/// The cursor of [row], the values of [columns] it holds, as a list in
/// JSON encoded in URL-safe base64.
///
/// The cursor is not signed: [_decodeCursor] reads it back as
/// parameters, so a forged one only moves within the rows the caller
/// reaches.
String _encodeCursor(
  Map<String, Object?> row,
  List<(String, bool)> columns,
) => base64Url.encode(
  utf8.encode(jsonEncode([for (final (name, _) in columns) row[name]])),
);

/// The refusal of a cursor that this query did not give.
const Refusal _forgedCursor = Refusal.invalid(
  'the cursor is not one of ours',
  field: 'after',
);

/// The values [cursor] holds, one per column of [columns].
///
/// Throws an `invalid` [Refusal] on the field `after` for a cursor that is
/// not base64 of a JSON list, holds another number of values, or holds a
/// null, a map or a list, which no column of an order can be compared
/// with.
List<Object?> _decodeCursor(
  String cursor,
  List<(String, bool)> columns,
) {
  try {
    final values = jsonDecode(utf8.decode(base64Url.decode(cursor)));
    if (values is! List || values.length != columns.length) throw _forgedCursor;
    if (values.any(
      (value) => value == null || value is Map || value is List,
    )) {
      throw _forgedCursor;
    }
    return values;
  } on FormatException {
    throw _forgedCursor;
  }
}
