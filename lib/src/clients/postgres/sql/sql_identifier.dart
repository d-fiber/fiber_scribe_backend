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

/// One part of a name: a lowercase letter or an underscore, then up to 62
/// lowercase letters, digits or underscores, the 63 bytes Postgres keeps.
final RegExp _part = RegExp(r'^[a-z_][a-z0-9_]{0,62}$');

/// [name], once checked to be a column name: a lowercase identifier
/// without a schema.
///
/// Throws an [ArgumentError] otherwise.
///
/// ```dart
/// columnName('owner_id'); // 'owner_id'
/// columnName('orders.owner_id'); // throws
/// ```
String columnName(String name) {
  if (name.contains('.') || !SqlIdentifier.isValid(name)) {
    throw ArgumentError.value(name, 'name', 'is not a column name');
  }
  return name;
}

/// The check and the quoting of the names written into SQL: tables, columns,
/// schemas.
///
/// A name cannot be a query parameter, so it is the one thing written into
/// the SQL text itself. It is therefore refused, never escaped, when it is
/// not a lower-case identifier of at most 63 characters, optionally prefixed
/// by a schema: `orders` or `billing.invoices`.
///
/// Escaping a name by hand is the classic way an injection slips in, and
/// a name with capitals or spaces would need quotes everywhere it is read.
/// Refusing it outright keeps the SQL text made of fixed pieces and names
/// known to be plain.
///
/// [isValid] and [quote] check a name, [quote] wraps each part in double
/// quotes, and [bounded] shortens a generated name to the 63 bytes Postgres
/// keeps. A valid name comes back quoted, and any other throws:
///
/// ```dart
/// SqlIdentifier.quote('billing.invoices'); // '"billing"."invoices"'
/// SqlIdentifier.quote('Orders'); // throws an ArgumentError
/// ```
abstract final class SqlIdentifier {
  /// Whether [name] is a name this package writes into SQL.
  static bool isValid(String name) {
    final parts = name.split('.');
    return parts.length <= 2 && parts.every(_part.hasMatch);
  }

  /// [name] quoted for SQL, each part in double quotes.
  ///
  /// Throws an [ArgumentError] when [name] is not valid.
  static String quote(String name) {
    if (!isValid(name)) {
      throw ArgumentError.value(name, 'name', 'is not a lower-case identifier');
    }
    return name.split('.').map((part) => '"$part"').join('.');
  }

  /// [full] as a Postgres name: itself up to 63 bytes, cut otherwise with
  /// a hash of the whole kept, so that two long names stay apart.
  ///
  /// Postgres would cut a longer name on its own, to its first 63 bytes,
  /// and two triggers or indexes whose names differ only past that point
  /// would collide. A cut name is its first 54 characters, an underscore and
  /// 8 hexadecimal digits of the hash, the same on every run.
  static String bounded(String full) {
    if (full.length <= 63) return full;
    var hash = 0;
    for (final unit in full.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return '${full.substring(0, 54)}_${hash.toRadixString(16).padLeft(8, '0')}';
  }
}
