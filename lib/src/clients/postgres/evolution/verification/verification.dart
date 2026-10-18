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

/// What `Postgres.verify` compares between the models and the database,
/// one check per subject.
///
/// A model that the database does not hold fails at its first query, in
/// production, far from its cause. Comparing at start-up stops the server
/// before it serves anything, naming each difference with the SQL that
/// closes it.
///
/// A [ServerCheck] compares what the whole server relies on, its role and
/// its keys, and a [TableCheck] what one table relies on, one subject each.
/// A check reads the catalog and changes nothing. Each difference is a
/// [SchemaDifference], what differs and the SQL that closes it when there
/// is one.
///
/// [differencesOf] runs them all:
///
/// ```dart
/// final found = await differencesOf(pool, Migrations.tables);
/// ```
library;

import 'package:postgres/postgres.dart' as pg;
import 'package:scribe/src/clients/postgres/evolution/schema_difference.dart';
import 'package:scribe/src/clients/postgres/protection/encryption/column_keys.dart';
import 'package:scribe/src/clients/postgres/protection/encryption/search_key.dart';
import 'package:scribe/src/clients/postgres/schema/column_schema.dart';
import 'package:scribe/src/clients/postgres/schema/index_schema.dart';
import 'package:scribe/src/clients/postgres/schema/soft_cascade.dart';
import 'package:scribe/src/clients/postgres/schema/table_schema.dart';
import 'package:scribe/src/clients/postgres/schema/type_schema.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/process/logging/logger.dart';

part 'server/key_check.dart';
part 'server/role_check.dart';
part 'table/audit_check.dart';
part 'table/catalog_rules_check.dart';
part 'table/columns_check.dart';
part 'table/enum_check.dart';
part 'table/existence_check.dart';
part 'table/leading_index_check.dart';
part 'table/primary_key_check.dart';
part 'table/reference_check.dart';
part 'table/soft_cascade_check.dart';
part 'table/view_check.dart';

/// The log of the checks, whose lines carry the scope `database:verify`:
/// what a check accepts but a project should still change.
const Logger _log = Logger('database:verify');

/// Every difference between [schemas] and the database [pool] reaches:
/// those of the server first, then those of each table in turn; empty when
/// they match.
Future<List<SchemaDifference>> differencesOf(
  pg.Pool<void> pool,
  List<TableSchema> schemas,
) async => [
  for (final check in ServerCheck.all)
    ...await check.differences(pool, schemas),
  for (final schema in schemas) ...await TableCheck.run(pool, schema),
];

/// A comparison of what the whole server relies on, over every table.
///
/// Some faults belong to no table but break them all, such as a role that
/// bypasses row-level security or a key that is not set. Checked once over
/// every table, each is named once instead of once per table.
///
/// The family is sealed: [RoleCheck] and [KeyCheck], listed in [all]. Each
/// reads the catalog or the configuration and changes nothing.
///
/// [differencesOf] runs them before the checks of each table, and they can
/// also be run one by one:
///
/// ```dart
/// for (final check in ServerCheck.all) {
///   print(await check.differences(pool, Migrations.tables));
/// }
/// ```
sealed class ServerCheck {
  /// A check of the server.
  const ServerCheck();

  /// The checks of the server, in the order their differences are named.
  static const List<ServerCheck> all = [RoleCheck(), KeyCheck()];

  /// The differences this check finds for [schemas] on [pool].
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    List<TableSchema> schemas,
  );
}

/// A comparison of one subject of one table with the database.
///
/// A table differs from its model in many ways, a column, a key, an index, a
/// policy, and each way has its own catalog query and its own SQL to close
/// it. One class per subject keeps each query short and lets a new subject be
/// added without touching the others.
///
/// The family is sealed, and [run] runs it in the order of [of]: a view has
/// only [ViewCheck], a table every other check, [ExistenceCheck] first. Each
/// check reads the catalog and changes nothing.
///
/// [run] answers the differences of one table, each with the SQL that closes
/// it:
///
/// ```dart
/// final found = await TableCheck.run(pool, orderTable.schema);
/// // [SchemaDifference('orders.note does not exist', 'ALTER TABLE "orders" ADD COLUMN "note" text;')]
/// ```
sealed class TableCheck {
  /// A check of a table.
  const TableCheck();

  /// The checks of [schema], in the order their differences are named: a
  /// view has its own, a table the others, its existence first.
  static List<TableCheck> of(TableSchema schema) => schema.view != null
      ? const [ViewCheck()]
      : const [
          ExistenceCheck(),
          ColumnsCheck(),
          LeadingIndexCheck(),
          SoftCascadeCheck(),
          AuditCheck(),
          PrimaryKeyCheck(),
          ReferenceCheck(),
          CatalogRulesCheck(),
          EnumCheck(),
        ];

  /// The differences of [schema] on [pool], every check run in turn; a
  /// table that does not exist stops at that one difference.
  static Future<List<SchemaDifference>> run(
    pg.Pool<void> pool,
    TableSchema schema,
  ) async {
    final differences = <SchemaDifference>[];
    for (final check in of(schema)) {
      final found = await check.differences(pool, schema);
      differences.addAll(found);
      if (check.endsWhenFound && found.isNotEmpty) break;
    }
    return differences;
  }

  /// Whether a difference found by this check makes every later check of
  /// the table pointless, as a missing table does.
  bool get endsWhenFound => false;

  /// The differences this check finds for [schema] on [pool].
  Future<List<SchemaDifference>> differences(
    pg.Pool<void> pool,
    TableSchema schema,
  );
}
