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

import 'package:scribe/src/clients/postgres/reaction/row_operation.dart';
import 'package:scribe/src/clients/postgres/reaction/table_reactions.dart';
import 'package:scribe/src/clients/postgres/reaction/trigger_outbox.dart';
import 'package:scribe/src/clients/postgres/sql/row_json.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/clients/postgres/sql/sql_literal.dart';

/// What Postgres runs for the reactions of one table: a function of its
/// own, and the Postgres trigger that calls it on each row.
///
/// The function copies the row into `__trigger_outbox__` in the same
/// transaction as the change, so a change that commits is never missed,
/// whatever code made it. It is written for its table: the name of the
/// table is a literal rather than `TG_TABLE_NAME`, which names the
/// partition on a partitioned table, and each `numeric` column is copied
/// as text, as every read of `database` takes it, so that no digit is lost.
///
/// An operation in [followed], one no release reacts to and only the
/// realtime of the table watches, is copied only while the table is
/// followed: while the sequence [followSequence] holds a moment, in
/// seconds since 1970, still to come. A sequence is read outside the
/// snapshot of the transaction, so the write sees the follow the instant
/// it is extended, whatever its isolation; a table row would hide it from
/// a transaction whose snapshot is older, and lose its change.
///
/// The installation compares it with the catalog and writes it only when
/// it differs:
///
/// ```dart
/// final capture = Capture(
///   reactions,
///   schema: 'public',
///   textColumns: ['total'],
///   operations: {RowOperation.insert},
///   followed: const {},
/// );
/// capture.createFunction; // CREATE OR REPLACE FUNCTION "public"."__trigger_orders__"() ...
/// ```
final class Capture {
  /// The capture of [operations] on the table of [reactions], in
  /// [schema], whose [textColumns] are copied as text, those of
  /// [followed] only while the table is followed.
  Capture(
    this.reactions, {
    required this.schema,
    required this.textColumns,
    required this.operations,
    required this.followed,
  });

  /// The name of the Postgres trigger on each watched table.
  static const String rowTrigger = '__trigger_row__';

  /// What `pg_proc.proconfig` holds for the function, which runs with a
  /// fixed search path so that no object a session puts first in its own
  /// path is called in place of a built-in.
  static const List<String> settings = ['search_path=pg_catalog, pg_temp'];

  /// The reactions captured.
  final TableReactions<Object?> reactions;

  /// The schema of the table, the function and the outbox.
  final String schema;

  /// The `numeric` columns of the table, copied as text.
  final List<String> textColumns;

  /// The operations the Postgres trigger records: those of [reactions],
  /// and those an instance of another release still reacts to on the same
  /// table, so that this capture never narrows what that release receives.
  final Set<RowOperation> operations;

  /// The operations of [operations] captured only while the table is
  /// followed, since no release reacts to them.
  final Set<RowOperation> followed;

  /// The name of the table watched.
  String get table => reactions.table;

  /// The name of the function.
  String get function => '__trigger_${table}__';

  /// The name of the sequence that says until when the table is followed.
  String get followSequence => followSequenceOf(table);

  /// The name of the sequence that says until when [table] is followed,
  /// `__follow_<table>__`, which fits 63 bytes for a table of 51
  /// characters.
  static String followSequenceOf(String table) => '__follow_${table}__';

  /// The type of the Postgres trigger, as `pg_trigger.tgtype` stores it:
  /// row-level, after each of [operations].
  int get rowType => operations.fold(
    _rowLevel,
    (type, operation) => type | operation.triggerBit,
  );

  /// The bit of `pg_trigger.tgtype` that marks a trigger fired for each
  /// row rather than once per statement.
  static const int _rowLevel = 1;

  /// The body of the function, as `pg_proc.prosrc` stores it.
  String get source {
    final buffer = StringBuffer(
      '\nDECLARE\n  old_row jsonb;\n  new_row jsonb;\nBEGIN\n',
    );
    if (followed.isNotEmpty) {
      final events = [
        for (final operation in RowOperation.values)
          if (followed.contains(operation)) SqlLiteral.quote(operation.sql),
      ];
      buffer.write(
        '  IF TG_OP IN (${events.join(', ')}) AND (SELECT s.last_value FROM '
        '${_qualified(followSequence)} s) <= '
        'extract(epoch FROM clock_timestamp()) THEN\n'
        '    RETURN NULL;\n'
        '  END IF;\n',
      );
    }
    buffer.write(
      "  IF TG_OP <> 'INSERT' THEN old_row := ${_row('OLD')}; END IF;\n"
      "  IF TG_OP <> 'DELETE' THEN new_row := ${_row('NEW')}; END IF;\n",
    );
    if (operations.contains(RowOperation.update)) {
      buffer.write(
        "  IF TG_OP = 'UPDATE' AND old_row = new_row THEN\n"
        '    RETURN NULL;\n'
        '  END IF;\n',
      );
    }
    buffer.write(
      '  INSERT INTO $_outbox (table_name, operation, old_row, new_row)\n'
      '  VALUES (${SqlLiteral.quote(table)}, TG_OP, old_row, new_row);\n'
      '  RETURN NULL;\n'
      'END;\n',
    );
    return buffer.toString();
  }

  /// The statement that creates or replaces the function.
  String get createFunction =>
      'CREATE OR REPLACE FUNCTION ${_qualified(function)}() RETURNS trigger '
      'LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp '
      'AS \$capture\$$source\$capture\$';

  /// The statement that creates the Postgres trigger.
  String get createTrigger {
    final events = [
      for (final operation in RowOperation.values)
        if (operations.contains(operation)) operation.sql,
    ];
    return 'CREATE TRIGGER $rowTrigger AFTER ${events.join(' OR ')} '
        'ON ${SqlIdentifier.quote('$schema.$table')} '
        'FOR EACH ROW EXECUTE FUNCTION ${_qualified(function)}()';
  }

  /// The JSON of the row [record], `OLD` or `NEW`, each `numeric` column
  /// as text.
  String _row(String record) => rowJsonSql(record, {
    for (final column in textColumns) column: textValueSql(record, column),
  });

  /// The outbox, qualified by [schema].
  String get _outbox => SqlIdentifier.quote('$schema.${TriggerOutbox.table}');

  /// [name], qualified by [schema] and quoted.
  String _qualified(String name) => SqlIdentifier.quote('$schema.$name');
}
