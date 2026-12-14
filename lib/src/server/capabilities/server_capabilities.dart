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
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/server/capabilities/auth_opening.dart';
import 'package:scribe/src/server/capabilities/bucket_opening.dart';
import 'package:scribe/src/server/capabilities/capability.dart';
import 'package:scribe/src/server/capabilities/cron_opening.dart';
import 'package:scribe/src/server/capabilities/database_opening.dart';
import 'package:scribe/src/server/capabilities/mail_opening.dart';
import 'package:scribe/src/server/capabilities/queue_opening.dart';
import 'package:scribe/src/server/capabilities/sms_opening.dart';
import 'package:scribe/src/server/capabilities/valkey_opening.dart';

/// The capabilities a server opens before the `init` of the project, in
/// the order they open: Valkey, the database, the mail, the SMS, the
/// storage, then `auth` for the [roles] of the project.
///
/// Valkey and the database come first, since the others lean on them, and
/// `auth` after the mail, whose `MAIL_URL` it reads. `init` runs once they
/// are open, so it may send an email or read a file.
///
/// ```dart
/// for (final capability in serviceCapabilities(roles: server.roles)) {
///   await capability.open(opening);
/// }
/// ```
@internal
List<Capability> serviceCapabilities({List<AuthClient> roles = const []}) => [
  const ValkeyOpening(),
  const DatabaseOpening(),
  const MailOpening(),
  const SmsOpening(),
  const BucketOpening(),
  AuthOpening(roles: roles),
];

/// The capabilities a server opens after the `init` of the project, in
/// the order they open: the queues, then the crons.
///
/// They run the work the project and the capabilities before them
/// declared, and `init` may give their callbacks before any of it runs.
///
/// ```dart
/// for (final capability in workerCapabilities()) {
///   await capability.open(opening);
/// }
/// ```
@internal
List<Capability> workerCapabilities() => const [QueueOpening(), CronOpening()];

/// Every capability of a server, in the order they open: the
/// [serviceCapabilities], then the [workerCapabilities].
///
/// A server closes them in the reverse order, so each closes once what
/// uses it has: the crons, then the queues, whose last jobs may still send
/// an email or read a file, and Valkey last.
///
/// ```dart
/// for (final capability in serverCapabilities().reversed) {
///   await capability.close();
/// }
/// ```
@internal
List<Capability> serverCapabilities({List<AuthClient> roles = const []}) => [
  ...serviceCapabilities(roles: roles),
  ...workerCapabilities(),
];
