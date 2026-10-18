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

/// The proof that the code holding it serves no account, which lets it
/// read and write past the owner filter of a table.
///
/// ```dart
/// Database.orders.unscoped(system).where((o) => o.status.eq('draft')).delete();
/// ```
///
/// A reaction to the changes of a table receives it; the project builds one
/// with [System.trusted] for work outside any request, such as a script or
/// an administrator's route it has guarded itself. scribe has no check that
/// keeps a route from building one, so the [origin] it carries, written with
/// every query that steps past the owner filter, is what tells afterwards
/// who did.
@immutable
final class System {
  /// The proof, for a package that runs work outside any request, named
  /// by [origin] in the journal of what stepped past the owner filter.
  ///
  /// The project calls it where it means to serve no account, and names the
  /// work in [origin].
  const System.trusted(this.origin);

  /// What holds this proof, such as `cron:purge-drafts` or `role:admin`,
  /// written with every query that steps past the owner filter.
  final String origin;
}
