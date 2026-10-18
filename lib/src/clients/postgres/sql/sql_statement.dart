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

import 'package:postgres/postgres.dart' as pg;
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/types/scope/system.dart';

/// A SQL text and its parameters, built piece by piece.
///
/// Values never enter the text: each one becomes a numbered placeholder,
/// `$1`, `$2`, and travels as a parameter, which is what makes the query
/// immune to injection. Names enter the text only through [writeIdentifier],
/// which refuses anything but a plain identifier.
///
/// Concatenating a value into SQL is how an injection happens. Building the
/// text through this type leaves no method that puts a value in it.
///
/// It is a mutable buffer, used once per statement by the queries of a
/// table, and [toSql] gives what `Postgres.execute` sends, with
/// [parameters].
///
/// A statement is built in a cascade, values going in as placeholders:
///
/// ```dart
/// final statement = SqlStatement()
///   ..write('SELECT * FROM ')
///   ..writeIdentifier('orders')
///   ..write(' WHERE status = ')
///   ..writeParameter('paid');
/// statement.text; // SELECT * FROM "orders" WHERE status = $1
/// statement.parameters; // ['paid']
/// ```
final class SqlStatement {
  /// The alias every statement on a table gives it, `t`, which `to_jsonb`
  /// reads the row through and a condition names a column by, so that a
  /// condition reading another relation with the same columns stays
  /// unambiguous.
  static const String tableAlias = 't';

  /// The text built so far.
  final StringBuffer _text = StringBuffer();

  /// The values of the placeholders written so far, in order.
  final List<Object?> _parameters = [];

  /// The proof the query runs past the owner filter with, or null for a
  /// query under it; a condition on another table reads it to filter that
  /// table the same way.
  System? system;

  /// Whether the statement reads a table that keeps its rows from some
  /// callers, through a condition on a relation, and so runs with the
  /// settings of its caller even when its own table keeps nothing.
  bool scoped = false;

  /// The SQL text built so far.
  String get text => _text.toString();

  /// The values of the placeholders, in order.
  List<Object?> get parameters => List.unmodifiable(_parameters);

  /// Appends [sql], a fixed piece of SQL written by this package.
  void write(String sql) => _text.write(sql);

  /// Appends the quoted identifier [name].
  void writeIdentifier(String name) => _text.write(SqlIdentifier.quote(name));

  /// Appends the column [name] of the table under [tableAlias], such as
  /// `t."owner_id"`.
  void writeAliasedColumn(String name) => _text
    ..write('$tableAlias.')
    ..write(SqlIdentifier.quote(name));

  /// Appends a placeholder for [value].
  void writeParameter(Object? value) {
    _parameters.add(value);
    _text.write('\$${_parameters.length}');
  }

  /// Whether a value of this statement is a text holding NUL, U+0000,
  /// alone or inside a list or a map.
  ///
  /// Postgres stores no NUL in a text, and refuses a parameter holding one
  /// with `22021` before reading the statement. A path parameter or a JSON
  /// body can carry one, so a table session asks this before it sends a
  /// statement, and refuses the caller rather than fail on the server. The
  /// scan reads each text once, without copying it.
  ///
  /// ```dart
  /// (SqlStatement()..writeParameter('a\u0000')).holdsNul; // true
  /// (SqlStatement()..writeParameter(['a', 'b'])).holdsNul; // false
  /// ```
  bool get holdsNul => _parameters.any(_holdsNul);

  /// Whether [value] is a text holding NUL, or a list or a map with one
  /// among its keys or values.
  static bool _holdsNul(Object? value) => switch (value) {
    final String text => text.contains('\u0000'),
    final Iterable<Object?> items => items.any(_holdsNul),
    final Map<Object?, Object?> map =>
      map.keys.any(_holdsNul) || map.values.any(_holdsNul),
    _ => false,
  };

  /// This statement as the postgres driver takes it.
  ///
  /// The text is sent as written, with no placeholder scanning, and the
  /// server infers each parameter's type from where it is used.
  pg.Sql toSql() =>
      pg.Sql(text, types: List.filled(_parameters.length, pg.Type.unspecified));
}
