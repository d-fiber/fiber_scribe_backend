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

part of '../verification.dart';

/// What the model declares beyond the types, compared in the words of
/// Postgres: the uniqueness, the default and the collation of each column,
/// the `CHECK` and `EXCLUDE` rules, the indexes and the row-level security.
///
/// Postgres keeps a default or a rule in its own words, `'open'::text` for
/// `'open'`, so the model's are not compared as written: a temporary copy
/// of the table takes them, and the copy and the table are read from the
/// catalog the same way. A copy that cannot be created, a type missing for
/// instance, gives none: the difference of the type is named already.
///
/// A `uuid` column that defaults to `gen_random_uuid()` where the model
/// says `scribe_uuidv7()` is not a difference. Both give a valid key, and
/// `Default.uuid` wrote the first before scribe had the second, so a table
/// created then would otherwise stop its server at the first start after
/// an upgrade. It writes a warning instead, with the `ALTER TABLE` that
/// moves the column to keys ordered by time, for a migration of the
/// project.
///
/// Policies that compare the owner or the member as text,
/// `"owner_id"::text = current_setting('fiber.owner', true)`, where the
/// model compares in the type of the column, are not a difference either.
/// They keep the same rows, but the cast hides the column from its index,
/// so a shared table scans its memberships at each statement. A database
/// migrated before the comparison in the type of the column holds them,
/// and its policies came from a migration that is never rewritten. The
/// check writes a warning with the statements that put the policies of the
/// model, for a migration of the project.
final class CatalogRulesCheck extends TableCheck {
  /// The check of the rules.
  const CatalogRulesCheck();

  @override
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    TableSchema schema,
  ) async {
    final _CatalogRead read;
    try {
      read = await pool.runTx((session) => _CatalogRead.of(session, schema));
    } on pg.ServerException {
      return const [];
    }
    return [
      ..._columns(schema, read),
      ..._security(schema, read),
      ..._indexes(schema, read),
      ..._rules(schema, read),
    ];
  }

  /// The defaults, collations and uniqueness of the columns of [schema].
  static List<SchemaDifference> _columns(
    TableSchema schema,
    _CatalogRead read,
  ) {
    final quoted = SqlIdentifier.quote(schema.name);
    final differences = <SchemaDifference>[];
    for (final column in schema.columns) {
      final expected = read.expected[column.name];
      final actual = read.actual[column.name];
      if (expected == null || actual == null) continue;
      final name = SqlIdentifier.quote(column.name);
      if (_randomUuid(column, actual)) {
        _log.warning(
          'a uuid column defaults to gen_random_uuid(), whose keys are not '
          'ordered by time; a migration moves it to scribe_uuidv7()',
          fields: {
            'table': schema.name,
            'column': column.name,
            'sql':
                'ALTER TABLE $quoted ALTER COLUMN $name SET DEFAULT '
                '${column.defaultSql};',
          },
        );
      } else if (column.defaultSql != null &&
          expected.defaultSql != actual.defaultSql) {
        differences.add(
          SchemaDifference(
            '${schema.name}.${column.name} defaults to '
                '${actual.defaultSql ?? 'nothing'}, the model says '
                '${column.defaultSql}',
            'ALTER TABLE $quoted ALTER COLUMN $name SET DEFAULT '
                '${column.defaultSql};',
          ),
        );
      }
      if (expected.collation != null &&
          expected.collation != actual.collation) {
        differences.add(
          SchemaDifference(
            '${schema.name}.${column.name} sorts by '
                '${actual.collation ?? 'the default collation'}, the model says '
                '${expected.collation}',
            'ALTER TABLE $quoted ALTER COLUMN $name TYPE ${column.sqlType} '
                'COLLATE "${column.collation}";',
          ),
        );
      }
      if (column.unique && !actual.unique) {
        differences.add(
          SchemaDifference(
            '${schema.name}.${column.name} is not unique, the model says it is',
            'ALTER TABLE $quoted ADD UNIQUE ($name);',
          ),
        );
      }
    }
    return differences;
  }

  /// Whether [column] says `scribe_uuidv7()`, the default of `Default.uuid`,
  /// and the database still gives it `gen_random_uuid()`, the default
  /// `Default.uuid` wrote before.
  static bool _randomUuid(ColumnSchema column, _Rules actual) =>
      column.defaultSql == 'scribe_uuidv7()' &&
      actual.defaultSql == 'gen_random_uuid()';

  /// The row-level security of [schema], when it is not the model's.
  static List<SchemaDifference> _security(
    TableSchema schema,
    _CatalogRead read,
  ) {
    if ((read.expectedSecurity, read.actualSecurity) case (
      final expected?,
      final actual?,
    ) when expected != actual) {
      final quoted = SqlIdentifier.quote(schema.name);
      final drops = [
        for (final line in actual.policies.split('\n'))
          if (line.isNotEmpty)
            'DROP POLICY ${SqlIdentifier.quote(line.split(' | ').first)} ON $quoted;\n',
      ].join();
      final sql = '$drops${schema.rowSecuritySql()}';
      if (actual == read.textSecurity) {
        _log.warning(
          'the row-level security compares the owner as text, so its '
          'policies scan the table; a migration puts the policies of the '
          'model',
          fields: {'table': schema.name, 'sql': sql},
        );
        return const [];
      }
      final state = actual.enabled && actual.forced
          ? 'not the policies of the model'
          : 'not enabled and forced';
      final difference = SchemaDifference(
        '${schema.name} keeps its rows from some callers, and its row-level '
        'security is $state',
        sql,
      );
      return [difference];
    }
    return const [];
  }

  /// The indexes of [schema] the database lacks, by their shape.
  static List<SchemaDifference> _indexes(
    TableSchema schema,
    _CatalogRead read,
  ) {
    final differences = <SchemaDifference>[];
    for (final MapEntry(key: shape, value: index)
        in read.expectedIndexes.entries) {
      if (read.actualIndexes.contains(shape)) continue;
      final unique = index.unique
          ? ', and nothing keeps its values unique'
          : '';
      differences.add(
        SchemaDifference(
          '${schema.name} lacks the index $shape of the model, so the reads '
          'it serves scan the table$unique',
          index.createSql(schema.name),
        ),
      );
    }
    return differences;
  }

  /// The `CHECK` and `EXCLUDE` rules of [schema] the database lacks.
  static List<SchemaDifference> _rules(TableSchema schema, _CatalogRead read) {
    final quoted = SqlIdentifier.quote(schema.name);
    final differences = <SchemaDifference>[];
    for (final check in read.expectedChecks.difference(read.actualChecks)) {
      final rule = check.startsWith('CHECK ')
          ? check.substring('CHECK '.length)
          : check;
      differences.add(
        SchemaDifference(
          '${schema.name} lacks the rule $rule of the model',
          'ALTER TABLE $quoted ADD $check;',
        ),
      );
    }
    return differences;
  }
}

/// What the catalog says of a column beyond its type.
typedef _Rules = ({String? defaultSql, String? collation, bool unique});

/// The row-level security of a table: whether it is enabled and forced,
/// and its policies as Postgres writes them, one per line.
typedef _Security = ({bool enabled, bool forced, String policies});

/// The rules of a table and of its temporary copy, read from the catalog
/// in one transaction, which drops the copy.
final class _CatalogRead {
  /// The rules read, expected from the copy and actual from the table.
  const _CatalogRead({
    required this.expected,
    required this.expectedChecks,
    required this.actual,
    required this.actualChecks,
    required this.expectedSecurity,
    required this.actualSecurity,
    required this.textSecurity,
    required this.expectedIndexes,
    required this.actualIndexes,
  });

  /// Creates the copy of [schema] on [session], and reads both.
  ///
  /// When the policies of the table are not those of the copy, a second
  /// copy, `__text_<table>`, takes the policies that compare the owner or
  /// the member as text, and gives [textSecurity].
  static Future<_CatalogRead> of(pg.Session session, TableSchema schema) async {
    final quoted = SqlIdentifier.quote(schema.name);
    final copy = SqlIdentifier.quote('__expected_${schema.name}');
    final definitions = [
      for (final column in schema.columns) column.localDefinition,
      for (final check in schema.checks) 'CHECK ($check)',
      ...schema.exclusionSql,
    ];
    await session.execute(
      'CREATE TEMP TABLE $copy (${definitions.join(', ')}) ON COMMIT DROP',
    );
    final current =
        (await session.execute(
              'SELECT quote_ident(current_schema())',
            )).single[0]!
            as String;
    final table = '$current.$quoted';
    final temporary = 'pg_temp.$copy';
    final guarded = schema.guarded;
    if (guarded) {
      await session.execute(
        schema.rowSecuritySql(temporary),
        queryMode: pg.QueryMode.simple,
      );
    }
    final expectedIndexes = <String, IndexSchema>{};
    for (final (number, index) in schema.indexes.indexed) {
      final name = '__expected_${schema.name}_$number';
      await session.execute(
        index.createSql('__expected_${schema.name}', name: name),
      );
      final found = await _indexesOf(session, temporary, name: name);
      expectedIndexes[found.single] = index;
    }
    final expectedSecurity = guarded
        ? await _securityOf(session, temporary)
        : null;
    final actualSecurity = guarded ? await _securityOf(session, table) : null;
    return _CatalogRead(
      expectedIndexes: expectedIndexes,
      actualIndexes: schema.indexes.isEmpty
          ? const {}
          : await _indexesOf(session, table),
      expected: await _rulesOf(session, temporary),
      expectedChecks: await _checksOf(session, temporary),
      actual: await _rulesOf(session, table),
      actualChecks: await _checksOf(session, table),
      expectedSecurity: expectedSecurity,
      actualSecurity: actualSecurity,
      textSecurity:
          expectedSecurity != actualSecurity && schema.scopeColumn != null
          ? await _textSecurityOf(session, schema)
          : null,
    );
  }

  /// The row-level security of a copy of [schema] whose policies compare
  /// the owner or the member as text, `TableSchema.textRowSecuritySql`.
  static Future<_Security> _textSecurityOf(
    pg.Session session,
    TableSchema schema,
  ) async {
    final copy = SqlIdentifier.quote('__text_${schema.name}');
    final definitions = [
      for (final column in schema.columns) column.localDefinition,
    ];
    await session.execute(
      'CREATE TEMP TABLE $copy (${definitions.join(', ')}) ON COMMIT DROP',
    );
    final temporary = 'pg_temp.$copy';
    await session.execute(
      schema.textRowSecuritySql(temporary),
      queryMode: pg.QueryMode.simple,
    );
    return _securityOf(session, temporary);
  }

  /// The rules of each column of the copy, by name.
  final Map<String, _Rules> expected;

  /// The `CHECK` and `EXCLUDE` rules of the copy.
  final Set<String> expectedChecks;

  /// The rules of each column of the table, by name.
  final Map<String, _Rules> actual;

  /// The `CHECK` and `EXCLUDE` rules of the table.
  final Set<String> actualChecks;

  /// The row-level security of the copy, or null for a table that keeps
  /// nothing.
  final _Security? expectedSecurity;

  /// The row-level security of the table, or null for one that keeps
  /// nothing.
  final _Security? actualSecurity;

  /// The row-level security of a copy whose policies compare the owner or
  /// the member as text, or null when the table keeps nothing, belongs to
  /// no one, or holds the policies of the model.
  final _Security? textSecurity;

  /// The indexes the model declares, by their shape on the copy.
  final Map<String, IndexSchema> expectedIndexes;

  /// The shapes of the indexes of the table.
  final Set<String> actualIndexes;

  /// The default, the collation other than the default one, and whether a
  /// unique index holds the column alone, of each column of [table], a
  /// qualified and quoted name.
  ///
  /// A unique index limited to the rows where the column is not null counts:
  /// null values never collide.
  static Future<Map<String, _Rules>> _rulesOf(
    pg.Session session,
    String table,
  ) async {
    final rows = await session.execute(
      pg.Sql(
        'SELECT a.attname::text, pg_get_expr(d.adbin, d.adrelid), '
        'CASE WHEN a.attcollation <> t.typcollation THEN co.collname::text END, '
        'EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = a.attrelid '
        'AND i.indisunique AND i.indnkeyatts = 1 AND i.indkey[0] = a.attnum '
        'AND (i.indpred IS NULL OR pg_get_expr(i.indpred, i.indrelid) = '
        "format('(%I IS NOT NULL)', a.attname))) "
        'FROM pg_attribute a JOIN pg_type t ON t.oid = a.atttypid '
        'LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum '
        'LEFT JOIN pg_collation co ON co.oid = a.attcollation '
        r'WHERE a.attrelid = $1::regclass AND a.attnum > 0 AND NOT a.attisdropped',
        types: [pg.Type.text],
      ),
      parameters: [table],
    );
    return {
      for (final row in rows)
        row[0]! as String: (
          defaultSql: row[1] as String?,
          collation: row[2] as String?,
          unique: row[3]! as bool,
        ),
    };
  }

  /// The `CHECK` and `EXCLUDE` rules of [table], a qualified and quoted
  /// name, as Postgres writes them.
  static Future<Set<String>> _checksOf(pg.Session session, String table) async {
    final rows = await session.execute(
      pg.Sql(
        'SELECT pg_get_constraintdef(oid) FROM pg_constraint '
        r"WHERE conrelid = $1::regclass AND contype IN ('c', 'x')",
        types: [pg.Type.text],
      ),
      parameters: [table],
    );
    return {for (final row in rows) row[0]! as String};
  }

  /// The row-level security of [table], a qualified and quoted name.
  static Future<_Security> _securityOf(
    pg.Session session,
    String table,
  ) async {
    final row = (await session.execute(
      pg.Sql(
        'SELECT c.relrowsecurity, c.relforcerowsecurity, '
        "(SELECT coalesce(string_agg(concat_ws(' | ', p.polname, p.polcmd, "
        'p.polpermissive, pg_get_expr(p.polqual, p.polrelid), '
        r"pg_get_expr(p.polwithcheck, p.polrelid)), E'\n' ORDER BY p.polname), '') "
        'FROM pg_policy p WHERE p.polrelid = c.oid) '
        r'FROM pg_class c WHERE c.oid = $1::regclass',
        types: [pg.Type.text],
      ),
      parameters: [table],
    )).single;
    return (
      enabled: row[0]! as bool,
      forced: row[1]! as bool,
      policies: row[2]! as String,
    );
  }

  /// The shape of each index of [table], a qualified and quoted name, or of
  /// the one named [name]: whether it is unique, then its method, columns
  /// and condition as Postgres writes them, without its name.
  static Future<Set<String>> _indexesOf(
    pg.Session session,
    String table, {
    String? name,
  }) async {
    final rows = await session.execute(
      pg.Sql(
        "SELECT CASE WHEN i.indisunique THEN 'UNIQUE ' ELSE '' END || "
        "regexp_replace(pg_get_indexdef(i.indexrelid), '^.* USING ', '') "
        'FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid '
        r'WHERE i.indrelid = $1::regclass AND ($2::text IS NULL OR c.relname = $2)',
        types: [pg.Type.text, pg.Type.text],
      ),
      parameters: [table, name],
    );
    return {for (final row in rows) row[0]! as String};
  }
}
