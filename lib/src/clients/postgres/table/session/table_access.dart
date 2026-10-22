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

part of 'table_session.dart';

/// The logger of the tables, whose lines carry the scope `database`.
const Logger _log = Logger('database');

/// The refusal of a read whose values hold one its column cannot read,
/// which names no value; `pageAfter` turns it into the refusal of a forged
/// cursor.
@internal
const Refusal unreadableValueRefusal = Refusal.invalid(
  'a value cannot be read in the type of its column',
);

/// What a [TableSession] reaches and how it runs a statement: whose rows,
/// through which condition and which policies, on which pool.
///
/// Every query and every write of the session goes through it, so the owner
/// filter and the row-level security read the same scope.
abstract base class _TableAccess<
  T extends JsonModel,
  K extends Object,
  W extends Where<W>,
  U extends Updates<U>,
  D extends Object
> {
  /// The access of [table], past the owner filter when [system] is given.
  _TableAccess(this.table, this.system);

  /// The table this session reads and writes.
  final TableClient<T, K, W, U, D> table;

  /// The proof under which this session reads and writes past the owner
  /// filter, or null when the filter applies; a table read along with it
  /// follows it.
  @internal
  final System? system;

  /// Every row this session lets the caller reach.
  Query<T, W, U> get all;

  /// Whose rows this session may reach, decided now from the request.
  @internal
  OwnerScope scope() => OwnerScope.resolve(
    table: table.name,
    ownerColumn: table.owner,
    members: table.schema.members,
    unscoped: system != null,
    hasPolicies:
        table.schema.policies.isNotEmpty ||
        (table.schema.view?.materialized ?? false),
  );

  /// Refuses a write on a view, which takes none.
  ///
  /// Throws a [StateError] naming the table when it is a view; does nothing
  /// otherwise.
  @internal
  void refuseView() {
    if (table.schema.view == null) return;
    throw StateError('${table.name} is a view, which takes no write.');
  }

  /// The condition every row this session reaches meets, to read, or to
  /// write when [write]; null when it reaches every row.
  ///
  /// It is the rows of the caller, or of its groups, together with those
  /// each policy granted to the caller adds; [MatchesNothing] when there
  /// are none. The row-level security of Postgres reads the same grants.
  @internal
  Condition? reach({required bool write}) {
    final scope = this.scope();
    if (scope.reachesEveryRow) return null;
    final reached = <Condition>[?scope.ownedRows(write: write)];
    for (final policy in grantedTo(
      RequestScope.current?.caller,
      write: write,
    )) {
      if (policy.column == null) return null;
      reached.add(GrantedRows(policy));
    }
    return switch (reached) {
      [] => const MatchesNothing(),
      [final only] => only,
      _ => Disjunction(reached),
    };
  }

  /// The policies of the table that grant rows to [caller], to read, or to
  /// write when [write].
  @internal
  Iterable<PolicySchema> grantedTo(Caller? caller, {required bool write}) {
    final (signedIn, role) = switch (caller) {
      AuthenticatedCaller(:final role) => (true, role),
      _ => (false, null),
    };
    return table.schema.policies.where(
      (policy) =>
          (policy.write || !write) &&
          policy.grants(signedIn: signedIn, role: role),
    );
  }

  /// Runs [statement] where this session runs, counted and timed for the
  /// request it serves as `Postgres.measured` does.
  ///
  /// On an owned table, the row-level security of Postgres is told whose
  /// rows the statement may reach, from the same scope as the filter.
  ///
  /// A read that says [fromReplica] goes to the replica when one is open
  /// and no transaction runs.
  ///
  /// A statement with a text holding NUL fails with an `invalid` [Refusal]
  /// that names no value, before it reaches Postgres
  /// ([SqlStatement.holdsNul]): a read throws it, which the server answers
  /// with a `400`, and a write answers it as its `Rejected`.
  ///
  /// A read of a table that Postgres refuses with an error of class `22`
  /// throws [unreadableValueRefusal] in its place, and writes the code
  /// alone in a `warning` line. The statement of a table casts nothing it
  /// reads, so such an error comes from a value the caller gave that its
  /// column cannot read: a key that is not a uuid (`22P02`), a date out of
  /// range. As an error it would answer a `500` and an error line holding
  /// the value; refused, it is a `400` that names no value, as the same
  /// value is in a write (`WriteFailure`). A view is left out, since its
  /// own SQL may cast a stored value and fail on it, which is a defect of
  /// the view, not of the caller.
  ///
  /// A write that succeeds wakes the delivery of the reactions once it
  /// commits (`Reactions.written`), so the change it made leaves the
  /// outbox without waiting for the next turn.
  ///
  /// ```dart
  /// await orderTable.find(const OrderId('not-a-uuid')); // throws invalid
  /// ```
  @internal
  Future<PostgresAnswer> execute(
    SqlStatement statement, {
    bool fromReplica = false,
  }) async {
    if (statement.holdsNul) throw _nulText;
    try {
      final result = await Postgres.measured(
        table.name,
        statement.text,
        () => _run(statement, fromReplica: fromReplica),
      );
      if (!_reads(statement)) Reactions.written(table.name);
      return result;
    } on PostgresServerError catch (error) {
      if (!_reads(statement) ||
          table.schema.view != null ||
          !SqlState.of(error).isDataException) {
        rethrow;
      }
      _log.warning(
        'read refused for a value its column cannot read',
        fields: {'table': table.name, 'code': error.code},
      );
      throw unreadableValueRefusal;
    }
  }

  /// The refusal of a statement whose values hold NUL, which no column
  /// stores, so that no condition could match it.
  static const Refusal _nulText = Refusal.invalid(
    'a text holds the character U+0000, which no column stores',
  );

  /// Runs [statement] on the pool or past the owner filter, as the table
  /// and the session say.
  ///
  /// A statement runs plain, in one round trip and without the settings of
  /// its caller, only when nothing it reaches reads them: a table without
  /// row-level security, and no condition on one that has it. A write on
  /// an audited table sends them too, since its trigger writes the account
  /// of `fiber.owner` and whether `fiber.scope` is `system` as the actor of
  /// the change; plain, it would name nobody, or whoever the transaction
  /// last ran a statement for.
  Future<PostgresAnswer> _run(
    SqlStatement statement, {
    required bool fromReplica,
  }) {
    if (!table.schema.guarded &&
        table.schema.view == null &&
        !statement.scoped &&
        !(table.schema.audited && !_reads(statement))) {
      return Postgres.plain(
        statement.text,
        statement.parameters,
        fromReplica: fromReplica,
      );
    }
    final past = system;
    if (past != null) {
      Postgres.recordBypass(past, table.name, statement.text);
    }
    return Postgres.execute(
      statement.text,
      statement.parameters,
      fromReplica: fromReplica,
      scope: past != null
          ? const RowScope.system()
          : RowScope.of(RequestScope.current?.caller),
    );
  }

  /// Whether [statement] only reads, which a statement of a table always
  /// says by its first word, `SELECT` or `EXPLAIN`; a write starts with
  /// `INSERT`, `UPDATE` or `DELETE`.
  static bool _reads(SqlStatement statement) {
    final text = statement.text;
    return text.startsWith('SELECT ') || text.startsWith('EXPLAIN ');
  }

  /// The JSON of a row of the table under its alias, `to_jsonb` with each
  /// `numeric` column replaced by its text, so that no digit is lost, and
  /// each column whose readers are limited null for any other caller.
  ///
  /// The database decides who reads, from the settings `Postgres.execute`
  /// sets for the statement, so the rule is the one the row-level security
  /// reads.
  @internal
  String rowExpression() {
    final text = table.textColumns.toSet();
    return rowJsonSql(TableSession.alias, {
      for (final column in table.schema.columns)
        if (column.readers != null || text.contains(column.name))
          column.name: _valueSql(column, text),
    });
  }

  /// The SQL of the value of [column] in [rowExpression]: as text when it
  /// is one of [text], and null to a caller who may not read it.
  String _valueSql(ColumnSchema column, Set<String> text) {
    final value = text.contains(column.name)
        ? textValueSql(TableSession.alias, column.name)
        : '${TableSession.alias}.${SqlIdentifier.quote(column.name)}';
    if (column.readers == null) return value;
    return 'CASE WHEN ${table.schema.readableSql(column)} THEN $value END';
  }

  /// The model of a row, by the name of its columns, whose `row` column
  /// holds [rowExpression].
  @internal
  T read(PostgresRow row) =>
      table.read(row.toColumnMap()['row']! as Map<String, Object?>);

  /// Writes ` (c1, c2) = (SELECT c1, c2 FROM jsonb_populate_record(...))`,
  /// which sets [columns] to their values in the JSON [json], each cast to
  /// the type of its column by Postgres, adds each of [increments] to its
  /// column, adds one to the version column of the table, and sets its time
  /// of change to now, when it has them.
  @internal
  void writeAssignment(
    SqlStatement statement,
    List<String> columns,
    String json, {
    Map<String, num> increments = const {},
  }) {
    var first = true;
    void separate() {
      if (!first) statement.write(',');
      first = false;
    }

    if (columns.isNotEmpty) {
      separate();
      _writeColumns(statement, columns);
      statement.write(' = (SELECT');
      _writeColumns(statement, columns, parenthesized: false);
      _writeRecords(statement, json, many: false);
      statement.write(')');
    }
    for (final MapEntry(key: column, value: delta) in increments.entries) {
      separate();
      final name = SqlIdentifier.quote(column);
      statement
        ..write(' $name = ${TableSession.alias}.$name + ')
        ..writeParameter(delta);
    }
    for (final stamp in _changeStamps()) {
      separate();
      statement.write(' $stamp');
    }
  }

  /// The assignments that count a write on a row of the table: one more on
  /// its version column, and now on its time of change, for those it has.
  ///
  /// Every update and every upsert that replaces a row writes them, so that
  /// a caller holding the row as it was read sees, by its version, that it
  /// changed.
  ///
  /// ```dart
  /// _changeStamps(); // ['"version" = t."version" + 1', '"changed_at" = now()']
  /// ```
  List<String> _changeStamps() => [
    if (table.schema.version case final column?)
      '${SqlIdentifier.quote(column)} = ${TableSession.alias}.${SqlIdentifier.quote(column)} + 1',
    if (table.schema.changedAt case final column?)
      '${SqlIdentifier.quote(column)} = now()',
  ];

  /// Writes ` FROM jsonb_populate_record(NULL::"table", $n::jsonb)`, the row
  /// the JSON object [json] holds, or `jsonb_populate_recordset` for the
  /// rows of the JSON array [json] when [many].
  ///
  /// Postgres casts each value to the type of its column, so the values of
  /// every write travel as one parameter whatever their number.
  void _writeRecords(
    SqlStatement statement,
    String json, {
    required bool many,
  }) {
    statement
      ..write(
        many
            ? ' FROM jsonb_populate_recordset(NULL::'
            : ' FROM jsonb_populate_record(NULL::',
      )
      ..writeIdentifier(table.name)
      ..write(', ')
      ..writeParameter(json)
      ..write('::jsonb)');
  }

  /// Writes `INSERT INTO "table" AS t (c1, c2) SELECT c1, c2 FROM ...`,
  /// which inserts the [columns] of the row, or the rows when [many], that
  /// [json] holds, as [_writeRecords] reads them.
  void _writeInsert(
    SqlStatement statement,
    List<String> columns,
    String json, {
    required bool many,
  }) {
    statement
      ..write('INSERT INTO ')
      ..writeIdentifier(table.name)
      ..write(' AS ${TableSession.alias}');
    _writeColumns(statement, columns);
    statement.write(' SELECT');
    _writeColumns(statement, columns, parenthesized: false);
    _writeRecords(statement, json, many: many);
  }

  /// The row [value] writes, claimed for the scope of this session: its
  /// owner filled with the caller when it is empty.
  ///
  /// The refusal is `invalid`, naming the field, for a value its column
  /// cannot hold, and `denied` for a row that names another owner, or on a
  /// table where the caller may write no row; a policy that grants the
  /// caller rows to write lets a row of another owner through, and the
  /// row-level security still checks it against the policy.
  WriteResult<Map<String, Object?>> _claimedRow(D value) {
    final Map<String, Object?> row;
    try {
      row = table.write(value);
    } on ColumnValueError catch (error) {
      return Rejected(TableSession.refusalOf(error));
    }
    final claimed = scope().claim(
      row,
      granted: grantedTo(RequestScope.current?.caller, write: true).isNotEmpty,
    );
    return claimed == null ? const Rejected(_notYours) : Written(claimed);
  }
}

/// Writes [columns] into [statement], each name checked, between
/// parentheses when [parenthesized], each after [prefix].
void _writeColumns(
  SqlStatement statement,
  List<String> columns, {
  bool parenthesized = true,
  String prefix = '',
}) {
  statement.write(parenthesized ? ' (' : ' ');
  for (final (index, name) in columns.indexed) {
    if (index > 0) statement.write(', ');
    statement
      ..write(prefix)
      ..writeIdentifier(name);
  }
  if (parenthesized) statement.write(')');
}
