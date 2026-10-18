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

/// The callers a table grants rows to, or a column lets read its value.
///
/// A grant names callers by what the server knows of them at each request,
/// signed in or not and the role of their account, rather than by account,
/// so that it holds for accounts created after the table.
///
/// [anyone] is every caller, [signedIn] every caller signed in to an
/// account, and [Grantee.role] the accounts of one role. The same grantee
/// is written as a condition of the queries and as a policy of Postgres,
/// which reads the caller from the settings each query sets. An empty role
/// is refused by the generator of `scribe_cli`.
///
/// A table takes one in `readableBy` and `writableBy`, a column in its
/// `readableBy`:
///
/// ```dart
/// ..readableBy(Grantee.signedIn)
/// ..writableBy(Grantee.role('admin'))
/// ```
@immutable
final class Grantee {
  /// A grantee of the kind [kind] that names no role, [anyone] or [signedIn].
  const Grantee._(this.kind) : role = null;

  /// The account whose role is [role], the word the deployment gives it.
  const Grantee.role(String this.role) : kind = 'role';

  /// Every caller of a request, signed in or not.
  static const Grantee anyone = Grantee._('anyone');

  /// Every caller signed in to an account.
  static const Grantee signedIn = Grantee._('signedIn');

  /// Which callers: `anyone`, `signedIn` or `role`.
  final String kind;

  /// The role granted, for a [Grantee.role]; null otherwise.
  final String? role;
}

/// The rows a grant of a table covers, by the value of one column.
///
/// A grant is written as a condition of the queries as well as in Postgres,
/// and only a condition both can say is accepted, so there is no SQL form
/// that the two could read differently.
///
/// It tests the column of one field for true, false or null. The generator
/// of `scribe_cli` refuses a field the table does not have, a test for true or
/// false on a field that is not a `bool`, and a test for null on a field
/// that is never null.
///
/// A grant takes it as `where`:
///
/// ```dart
/// ..readableBy(Grantee.anyone, where: PolicyWhere.isTrue('published'))
/// ```
@immutable
final class PolicyWhere {
  /// The rows whose boolean [field] is true.
  const PolicyWhere.isTrue(this.field) : test = 'isTrue';

  /// The rows whose boolean [field] is false.
  const PolicyWhere.isFalse(this.field) : test = 'isFalse';

  /// The rows whose [field] is null.
  const PolicyWhere.isNull(this.field) : test = 'isNull';

  /// The rows whose [field] is not null.
  const PolicyWhere.isNotNull(this.field) : test = 'isNotNull';

  /// The field tested.
  final String field;

  /// The test: `isTrue`, `isFalse`, `isNull` or `isNotNull`.
  final String test;
}
