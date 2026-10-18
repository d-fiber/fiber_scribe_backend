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

import 'package:meta/meta.dart';
import 'package:scribe/src/clients/postgres/protection/owner/scope_setting.dart';
import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';
import 'package:scribe/src/clients/postgres/sql/sql_literal.dart';

/// Which callers a [PolicySchema] grants, the cases of an access of a table
/// of `scribe.yaml`: `anyone`, `signedIn` or `{ role: name }`.
///
/// The code reads it in [PolicySchema.grants] and Postgres in
/// [PolicySchema.conditionSql], so both filters let the same callers
/// through.
enum PolicyGrantee {
  /// Every caller of a request, signed in or not.
  anyone,

  /// Every caller signed in to an account, whatever its role.
  signedIn,

  /// The accounts of one role, named by [PolicySchema.role].
  role,
}

/// How a [PolicySchema] tests its column, the cases of the `where` of an
/// access of `scribe.yaml`, each written as an `IS` test so that null never
/// matches by accident.
enum PolicyTest {
  /// The value is true, `IS TRUE`; null does not pass.
  isTrue('IS TRUE'),

  /// The value is false, `IS FALSE`; null does not pass.
  isFalse('IS FALSE'),

  /// The value is null, `IS NULL`.
  isNull('IS NULL'),

  /// The value is not null, `IS NOT NULL`.
  isNotNull('IS NOT NULL');

  /// A test written [sql] after its column.
  const PolicyTest(this.sql);

  /// The test in SQL, written after the column it tests.
  final String sql;
}

/// A grant of rows a table of `scribe.yaml` declares, written by the
/// generator of `scribe_cli` from its `readableBy` or its `writableBy`.
///
/// An owned table shows each account only its own rows, yet some rows are
/// meant for others: a published post for anyone, every row for an
/// administrator. A grant written once in the declaration is applied both by the
/// filter of the code and by a permissive policy of Postgres, rather than
/// by a condition each route would have to remember.
///
/// It says who is granted ([grantee], and [role] for a role), which rows
/// ([column] tested by [test], or every row), and whether to write as well
/// as read. [grants] answers for a caller in the code, [conditionSql] is
/// the same rule for Postgres, read from the settings `fiber.owner` and
/// `fiber.role` that the Postgres driver sets for each statement, and [createSql]
/// writes the policy. It also serves as the readers of a column, in
/// `ColumnSchema.readers`.
///
/// The generated code lists it in `TableSchema.policies`:
///
/// ```dart
/// const published = PolicySchema(
///   write: false,
///   grantee: PolicyGrantee.anyone,
///   column: 'published',
///   test: PolicyTest.isTrue,
/// );
///
/// published.conditionSql; // "published" IS TRUE
/// published.grants(signedIn: false); // true
/// ```
@immutable
final class PolicySchema {
  /// The rows meeting [test] on [column], or all of them when [column] is
  /// null, granted to [grantee], of [role] for a role, to write as well
  /// when [write].
  const PolicySchema({
    required this.write,
    required this.grantee,
    this.role,
    this.column,
    this.test,
  });

  /// Whether the rows are granted to write as well as to read.
  final bool write;

  /// Which callers are granted.
  final PolicyGrantee grantee;

  /// The role granted, by name, for [PolicyGrantee.role]; null otherwise.
  final String? role;

  /// The column tested, or null for every row.
  final String? column;

  /// The test of [column], set with it and null without it.
  final PolicyTest? test;

  /// Whether this grant reaches a caller signed in to an account of [role]
  /// when [signedIn], or one signed in to none.
  ///
  /// It answers for the caller only, not the rows: [column] and [test] are
  /// left to the query.
  ///
  /// ```dart
  /// const admins = PolicySchema(
  ///   write: true,
  ///   grantee: PolicyGrantee.role,
  ///   role: 'admin',
  /// );
  /// admins.grants(signedIn: true, role: 'admin'); // true
  /// admins.grants(signedIn: true, role: 'member'); // false
  /// ```
  bool grants({required bool signedIn, String? role}) => switch (grantee) {
    PolicyGrantee.anyone => true,
    PolicyGrantee.signedIn => signedIn,
    PolicyGrantee.role => signedIn && role == this.role,
  };

  /// The SQL condition of this grant, as the row-level security reads it
  /// from `fiber.owner` and `fiber.role`.
  ///
  /// The test on the caller and the test on [column] are joined by `AND`;
  /// a grant to anyone of every row is `true`.
  String get conditionSql {
    final who = switch (grantee) {
      PolicyGrantee.anyone => null,
      PolicyGrantee.signedIn =>
        "coalesce(${ScopeSetting.owner.currentSql}, '') <> ''",
      PolicyGrantee.role =>
        '${ScopeSetting.role.currentSql} = ${SqlLiteral.quote(role!)}',
    };
    final which = switch ((column, test)) {
      (final column?, final test?) =>
        '${SqlIdentifier.quote(column)} ${test.sql}',
      _ => null,
    };
    final parts = [?who, ?which];
    return parts.isEmpty ? 'true' : parts.join(' AND ');
  }

  /// The statement that creates this grant on [target], a quoted table, as
  /// the policy [name].
  ///
  /// A read grant is a policy `FOR SELECT`; a write grant covers every
  /// command, with the same condition in `USING` and `WITH CHECK`, so a
  /// granted caller cannot write a row out of its own reach.
  String createSql(String target, String name) {
    final condition = conditionSql;
    return write
        ? 'CREATE POLICY $name ON $target USING ($condition) '
              'WITH CHECK ($condition);'
        : 'CREATE POLICY $name ON $target FOR SELECT USING ($condition);';
  }
}
