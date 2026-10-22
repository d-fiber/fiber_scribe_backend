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

import 'package:engine/services.dart';
import 'package:scribe/src/clients/postgres/connection/database_session.dart';

/// Sets each of [settings] for the transaction of [session] only, in one
/// statement.
///
/// Each pair of name and value becomes a `set_config(name, value, true)` of a
/// single `SELECT`, with both as parameters, so that a value never enters the
/// text of the SQL. Behind a pooler in transaction mode it is the only way a
/// setting such as `statement_timeout` or `fiber.owner` reaches the
/// connection that runs the transaction, and it never outlives it. An empty
/// [settings] sends nothing.
///
/// ```dart
/// await setLocal(session, [('fiber.owner', accountId), ('lock_timeout', '10000')]);
/// ```
Future<void> setLocal(
  DatabaseSession session,
  List<(String, String)> settings,
) async {
  if (settings.isEmpty) return;
  final calls = [
    for (var i = 0; i < settings.length; i++)
      'set_config(\$${2 * i + 1}, \$${2 * i + 2}, true)',
  ];
  await session.execute(
    'SELECT ${calls.join(', ')}',
    types: List.filled(2 * settings.length, PostgresTypes.text),
    parameters: [
      for (final (name, value) in settings) ...[name, value],
    ],
  );
}

/// The `SELECT` that sets each of [settings] for the transaction only, with
/// the names and values written in its text, or null when one of them holds
/// a character outside [_literal].
///
/// Inside a transaction, a statement with parameters is an exchange of its
/// own, where a statement without parameters goes in one exchange of the
/// simple protocol, which also carries the `BEGIN` or the savepoint before
/// it. A value enters the text
/// only when it holds nothing but letters, digits and `_.:@/+=,"-`, none of
/// which a quote, a backslash or a dollar could follow to end the literal,
/// whatever `standard_conforming_strings` says: an account identifier, a
/// role, a number of milliseconds or a quoted schema. Any other value goes
/// through [setLocal] and its parameters.
///
/// ```dart
/// setLocalSql([('fiber.owner', 'a1b2'), ('fiber.scope', '')]);
/// // SELECT set_config('fiber.owner', 'a1b2', true), set_config('fiber.scope', '', true)
/// setLocalSql([('fiber.owner', "o'neil")]); // null
/// ```
String? setLocalSql(List<(String, String)> settings) {
  final calls = <String>[];
  for (final (name, value) in settings) {
    if (!_literal.hasMatch(name) || !_literal.hasMatch(value)) return null;
    calls.add("set_config('$name', '$value', true)");
  }
  return 'SELECT ${calls.join(', ')}';
}

/// The characters a name or a value of [setLocalSql] may hold to be
/// written in the text of the SQL, none of which ends or escapes a string
/// literal.
final RegExp _literal = RegExp(r'^[A-Za-z0-9_.:@/+=,"-]*$');
