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

import 'dart:io';

import 'package:scribe/src/capabilities/primitives/cron/cron_client.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_client.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/server/server_migrations.dart';
import 'package:scribe/src/server/server_mode.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// The server of a scribe project: what opens before it listens, the routes
/// it serves, and how it starts, stops and reloads.
///
/// Every project opens the same services in the same order, and only a few
/// things differ from one project to the next: its environment file, its
/// models and migrations, its `init`, its queues and crons, and its routes.
/// The fixed part lives here, written and tested once, and `scribe dev` and
/// `scribe build` generate a subclass, `App` in `.scribe/app.dart` or
/// `build/bin/app.dart`, that overrides only what the project declares.
///
/// [run] sets the [Environment], the variables of [fileVariables] under those
/// of the process, takes the port from `PORT`, sets the level and the format of
/// the log from `LOG_LEVEL` and `LOG_FORMAT` before any line is written, opens
/// Valkey with `VALKEY_URL`, trusting the authority of `VALKEY_CA_CERT` when
/// set, its pool divided among the isolates, the rate limiter and the cache on
/// it, the keys of the cache under the `prefix` of `VALKEY_URL`, then Postgres
/// with `DATABASE_URL` and the variables that go with it: `DATABASE_CA_CERT`,
/// `DATABASE_ENCRYPTION_KEYS`, `DATABASE_SEARCH_KEY`, `DATABASE_READ_URL` and
/// `DATABASE_DIRECT_URL`, each optional. It then calls [registerModels], opens
/// the mail when `MAIL_URL` is set, the SMS when `SMS_URL` is and the storage
/// when `BUCKET_URL` is, opens `auth` with the [roles] when the project
/// declares one, registers the tables of what it opened and the migrations of
/// the project, by [registerMigrations], through [ServerMigrations], calls
/// [init], opens the queues on `QUEUE_URL` and the [crons], with the sweep of
/// `auth` and the reconciliation of the storage, their pauses and last runs
/// kept in Postgres, migrates the database, starts its reactions, the consumers
/// of the queues and the loop of the crons, and hands over to its [ServerMode].
/// With a role, the routes run behind the authentication of `auth`, which
/// proves the bearer of an access token. The engine of `scribe/core/` serves
/// it: it routes each request by the table of [scribeRoutes], gives the files
/// of `public/`, CORS for the origins of `CORS_ORIGINS`, the security headers
/// and the deadline of each route, and answers what no route serves with the
/// JSON of its refusals. Ahead of the routes, the server answers its health
/// probes under `/_health` and, to the bearer of `METRICS_TOKEN`, the metrics
/// of the whole process on `/_metrics`. A variable that is missing or unusable,
/// such as a certificate that is not PEM or a key that is not 32 bytes, or a
/// service that does not answer, stops it before it listens with a
/// `ConfigurationError` or a [StateError] that names the variable and never
/// quotes its value.
///
/// [ProductionMode] serves on several isolates, one per core unless
/// `ISOLATES` says otherwise. Each isolate opens every service for itself
/// and runs [init], as one more instance of the server would, since static
/// state, such as the pools, the registered models or what [init] sets,
/// belongs to one isolate. A subclass is therefore sent to each isolate as
/// it is: its fields, if it has any, must be values an isolate can send.
///
/// A subclass overrides [routes], and whichever of the other members its
/// project declares; the defaults declare nothing.
///
/// ```dart
/// final class App extends ScribeServer {
///   const App();
///
///   @override
///   Map<String, String> get fileVariables => {'VALKEY_URL': '...'};
///
///   @override
///   Handler routes() => Router()..all('/', Endpoints([Welcome()]).call);
/// }
///
/// Future<void> main() => const App().run(const ProductionMode());
/// ```
abstract base class ScribeServer {
  /// A server, which holds no state of its own.
  const ScribeServer();

  /// The variables of the `.env` of the project, which `scribe dev` writes
  /// into the server it generates and a variable of the process overrides.
  ///
  /// Empty by default and in a production build, so the server reads the
  /// process alone.
  Map<String, String> get fileVariables => const {};

  /// Registers the `fromJson` of every model the routes and queues decode.
  ///
  /// [run] calls it before [init], which may read a model, and the
  /// development server calls it again on every hot reload, so a changed
  /// `fromJson` takes effect without a restart.
  void registerModels() {}

  /// Registers the migrations of the project, once per isolate.
  ///
  /// A second registration is refused, so a hot reload never calls it again.
  /// The tables of scribe are no migrations and are created before any of them,
  /// so a migration of the project may reference `__accounts__`; the database
  /// migrates once [init] has run. In a server of several isolates, the first
  /// migrates before the others start, which then find nothing left to apply.
  void registerMigrations() {}

  /// The `init` of the project's `main.dart`, run once in each isolate with
  /// the [address] and [port] the server will listen on.
  ///
  /// The mail and the storage are open, so it may send or read a file, and
  /// the queues and the crons are not yet, so it may give the callbacks of
  /// `SmtpCapability` and `CronCapability` before any email or cron runs.
  /// What it registers, a callback or a family, lives in the isolate that
  /// ran it, so each isolate of a production server runs it; a write that
  /// must happen once per deployment belongs in a migration, which runs
  /// once whatever the number of isolates.
  Future<void> init(InternetAddress address, int port) async {}

  /// The queues of `lib/`, which open on `QUEUE_URL` beside the queue of
  /// the mail.
  ///
  /// A project that declares one, or that sends mail, requires
  /// `QUEUE_URL`; otherwise no queue opens, whether it is set or not.
  List<QueueClient<JsonModel>> get queues => const [];

  /// The crons of `lib/`, whose loop starts last, once the server is ready.
  List<CronClient> get crons => const [];

  /// The roles of the accounts of `lib/`.
  ///
  /// A project that declares one turns `auth` on: [run] opens it with the
  /// secrets of the environment (`SESSION_SECRET`, `TOKEN_SECRET`, and
  /// `PUBLIC_URL` with `MAIL_URL`) before [init], adds its sweep to the
  /// crons, and serves the routes behind its authentication. Without one,
  /// none of these variables is read.
  List<AuthClient> get roles => const [];

  /// Whether the project has a `public/` folder, whose files the server
  /// tries before the routes.
  bool get servesStaticFiles => false;

  /// The flat routes of `routes/`, one [ScribeRoute] per file, which the
  /// generated server returns from its `buildRoutes()`, or null, the
  /// default, for a server whose [routes] is written by hand.
  ///
  /// The engine routes a request by itself, so it takes this list as its
  /// table, one route per method of each file with the bounds of its
  /// class, and hands each request to the handler of its route without
  /// matching it again in Dart. A server that gives none is served through
  /// one handler for every request, [routes], which the engine reaches for
  /// every path its table does not hold.
  List<ScribeRoute>? scribeRoutes() => null;

  /// The handler of `routes/`: the global middleware around a router that
  /// mounts each folder.
  ///
  /// It is built once each time the server starts listening, never per
  /// request; the per-request scope is opened around it by this class. The
  /// generated server serves [scribeRoutes] instead, and keeps this one for
  /// a test that calls the routes in memory.
  Handler routes();

  /// Opens every service, then serves in [mode] until the process ends.
  ///
  /// The settings of the engine are checked first, so that a
  /// `MAX_CONCURRENT_REQUESTS` out of bounds, or a `CORS_ORIGINS` that is
  /// not a list of origins, stops the server with a `ConfigurationError`
  /// that names the variable, before a service opens or a migration runs.
  Future<void> run(ServerMode mode) => runServer(this, mode);
}
