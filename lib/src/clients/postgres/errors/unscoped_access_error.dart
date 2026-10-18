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

import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/scope/system.dart';

/// A table owned by someone, reached with no request to say who is asking.
///
/// A queue job, a cron or a start-up job has no caller, so the owner
/// filter cannot be applied. Reading every row in silence would let code
/// reached from a request by mistake read every account; reading none would
/// hide the bug. The code must say so with `unscoped(system)`, having decided
/// in its own way what it may touch, and must carry the owner of what it
/// writes itself.
///
/// It is a [ProgrammingError] thrown by a query on a table with an owner, a
/// membership or a policy, run outside a request and without a [System].
///
/// The fix passes the proof the cron or the job receives:
///
/// ```dart
/// await orderTable.where((o) => o.status.eq(OrderStatus.open)).count(); // throws in a cron
/// await orderTable.unscoped(run.system).where((o) => o.status.eq(OrderStatus.open)).count();
/// ```
final class UnscopedAccessError extends ProgrammingError {
  /// An error for the owned table [table].
  UnscopedAccessError(String table)
    : super(
        'The table $table belongs to its owners and was reached outside a '
        'request.\nCall unscoped(system) on it, with the System of the cron, the '
        'job, the trigger or the route that runs it.',
      );
}
