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

import '../../../types/errors/programming_error.dart';
import '../connection/database_pools.dart';

/// The pools of the database `Postgres.open` opened in this isolate.
///
/// The connection is one per isolate and kept static, so that a table, a
/// statement or a migration reaches it from anywhere. It is held here, in
/// one place, and not in each library that runs a statement: `Postgres`
/// opens and closes it, and the statements read it.
@internal
abstract final class OpenPools {
  /// The pools of the open database, null before `Postgres.open` and after
  /// `Postgres.close`, which alone set it.
  static DatabasePools? current;

  /// The pools of the open database.
  ///
  /// Throws a [BindingError] before `Postgres.open`, naming
  /// `DatabaseCapability.open`.
  static DatabasePools require() =>
      current ??
      (throw BindingError.byServer(
        'the database',
        testing: 'call DatabaseCapability.open',
      ));
}
