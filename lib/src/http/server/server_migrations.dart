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

import 'package:scribe/src/capabilities/messages/smtp/smtp_capability.dart';
import 'package:scribe/src/capabilities/primitives/cron/cron_capability.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/storage/bucket/bucket_capability.dart';

/// The owners of tables a scribe server registers migrations for, and the
/// order in which they migrate.
///
/// The server registers them as it opens each capability, and the
/// database program of `scribe_cli`, which shows and applies the migrations
/// of a project without opening anything, registers the same ones: both go
/// through [register], so the program never lists a table the server
/// would not build, nor in another order. The order matters to a project:
/// its migrations, under `app`, run after those of the mail, the storage
/// and `auth`, so that one of them may reference `__accounts__`.
///
/// Each flag says whether the server opens that capability; [app]
/// registers the migrations of the project, when it has any.
///
/// ```dart
/// ServerMigrations(
///   auth: true,
///   app: () => Migrations.register('app', Migrations.read('migrations')),
///   cron: true,
/// ).register();
/// await DatabaseCapability.migrate();
/// ```
final class ServerMigrations {
  /// The migrations of a server that opens what the flags say, with the
  /// project's registered by [app].
  const ServerMigrations({
    this.mail = false,
    this.bucket = false,
    this.auth = false,
    this.app,
    this.queue = false,
    this.cron = false,
  });

  /// Whether the server opens the mail, whose suppression list lives in
  /// Postgres.
  final bool mail;

  /// Whether the server opens the storage, whose index lives in Postgres.
  final bool bucket;

  /// Whether the server opens `auth`, for a project that declares a role.
  final bool auth;

  /// Registers the migrations of the project under `app`, or null for a
  /// project without any.
  final void Function()? app;

  /// Whether the server opens queues, its own for the mail and the SMS
  /// included, whose outbox lives in Postgres.
  final bool queue;

  /// Whether the server opens crons, the sweep of `auth` and the
  /// reconciliation of the storage included, whose pauses and last runs
  /// live in Postgres.
  final bool cron;

  /// Registers the migrations of every owner this server opens, in the
  /// order they run: `mail`, `storage`, `auth`, `app`, `queue`, `cron`.
  ///
  /// An owner a capability registered when it opened keeps its place,
  /// since each owner registers once.
  void register() {
    if (mail) SmtpCapability.registerMigrations();
    if (bucket) BucketCapability.registerMigrations();
    if (auth) AuthCapability.registerMigrations();
    app?.call();
    if (queue) QueueCapability.registerMigrations();
    if (cron) CronCapability.registerMigrations();
  }
}
