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

import 'package:scribe/src/clients/postgres/sql/sql_identifier.dart';

/// A setting of the Postgres session that tells the row-level security
/// policies who is asking.
///
/// Each transaction sets the three for its caller (`RowScope.settings`),
/// and every policy, view and trigger scribe writes reads them back. Naming
/// them here keeps the writer and the readers on the same three names.
/// The type implements [String], so a setting goes wherever a setting name
/// goes, in a constant list too.
///
/// ```dart
/// ScopeSetting.owner.currentSql; // current_setting('fiber.owner', true)
/// const settings = [(ScopeSetting.scope, 'system')];
/// ```
extension type const ScopeSetting._(String key) implements String {
  /// The identifier of the account whose rows are reached, empty for none.
  static const ScopeSetting owner = ScopeSetting._('fiber.owner');

  /// `system` for a scope past the owner filter, empty otherwise.
  static const ScopeSetting scope = ScopeSetting._('fiber.scope');

  /// The role of the account, which a policy may grant rows to, empty for
  /// none.
  static const ScopeSetting role = ScopeSetting._('fiber.role');

  /// The SQL that reads this setting in the current transaction, null when
  /// it was never set.
  String get currentSql => "current_setting('$key', true)";

  /// The SQL condition that [column], of the type Postgres names [type],
  /// holds this setting, false when the setting is empty or unset.
  ///
  /// The setting is cast to the type of the column rather than the column
  /// to text: a cast column hides it from its index, and a policy that
  /// reads the members of a group would scan the whole table of the
  /// memberships at each statement. A setting the type refuses, an owner
  /// that is not a `uuid` for a `uuid` column, fails the statement, as the
  /// same value bound by the filter of the code does.
  ///
  /// ```dart
  /// ScopeSetting.owner.matchSql('owner_id', 'uuid');
  /// // "owner_id" = nullif(current_setting('fiber.owner', true), '')::uuid
  /// ```
  String matchSql(String column, String type) =>
      "${SqlIdentifier.quote(column)} = nullif($currentSql, '')::$type";

  /// The SQL condition that [column], cast to text, holds this setting: the
  /// comparison of the policies of a database migrated before [matchSql],
  /// which `Postgres.verify` accepts with a warning.
  ///
  /// ```dart
  /// ScopeSetting.owner.textMatchSql('owner_id');
  /// // "owner_id"::text = current_setting('fiber.owner', true)
  /// ```
  String textMatchSql(String column) =>
      '${SqlIdentifier.quote(column)}::text = $currentSql';
}
