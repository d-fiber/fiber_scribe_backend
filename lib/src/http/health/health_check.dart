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

import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/valkey/valkey.dart';

/// One service the readiness probe of a server checks, by a cheap call
/// that answers only when the service does.
///
/// A server that cannot reach its database or its Valkey answers every
/// request with a 500, and a load balancer that keeps sending it traffic
/// turns an outage of one instance into errors for the users it serves.
/// Each check is the smallest call that proves the service answers, so
/// that a probe every few seconds costs the service nothing it would
/// notice.
///
/// `withHealth` runs [database] and [valkey], the two services every scribe
/// server opens; a test passes checks of its own.
///
/// ```dart
/// final check = HealthCheck('cache', () => store.ping());
/// await check.probe(); // completes when the cache answers
/// ```
final class HealthCheck {
  /// A check named [name] that passes when [probe] completes.
  const HealthCheck(this.name, this.probe);

  /// The database, checked with `SELECT 1` on the pool every query uses.
  ///
  /// The query waits for a free connection like any other, so a pool
  /// exhausted by slow queries fails the check once the deadline of the
  /// probe passes, which is the state the probe exists to report. It
  /// fails before `DatabaseCapability.open`.
  static final HealthCheck database = HealthCheck(
    'database',
    () => Postgres.session.execute('SELECT 1'),
  );

  /// Valkey, checked with `PING` on the pool of [Valkey.client].
  ///
  /// It fails before [Valkey.open].
  static final HealthCheck valkey = HealthCheck(
    'valkey',
    () => Valkey.client.command(['PING']),
  );

  /// The name the log of a failed probe gives the service, in lower case,
  /// such as `database`.
  final String name;

  /// The call that completes when the service answers, and throws or never
  /// completes when it does not.
  final Future<void> Function() probe;
}
