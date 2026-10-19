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

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:engine/engine.dart' as engine;
import 'package:scribe/src/capabilities/messages/sms/sms_capability.dart';
import 'package:scribe/src/capabilities/messages/smtp/address/allowed_domains.dart';
import 'package:scribe/src/capabilities/messages/smtp/smtp_capability.dart';
import 'package:scribe/src/capabilities/primitives/cron/cron_capability.dart';
import 'package:scribe/src/capabilities/primitives/cron/cron_client.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_capability.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_client.dart';
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/auth_settings.dart';
import 'package:scribe/src/capabilities/storage/bucket/bucket_capability.dart';
import 'package:scribe/src/capabilities/storage/cache/cache_capability.dart';
import 'package:scribe/src/capabilities/storage/database/database_capability.dart';
import 'package:scribe/src/clients/valkey/valkey.dart';
import 'package:scribe/src/http/alchemy/alchemy.dart';
import 'package:scribe/src/http/health/health.dart';
import 'package:scribe/src/http/messages/method.dart';
import 'package:scribe/src/http/metrics/metrics_endpoint.dart';
import 'package:scribe/src/http/metrics/request_metrics.dart';
import 'package:scribe/src/http/middleware/cors.dart';
import 'package:scribe/src/http/middleware/request_deadline.dart';
import 'package:scribe/src/http/middleware/request_scope_middleware.dart';
import 'package:scribe/src/http/middleware/security_headers.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/http/server/isolate_count.dart';
import 'package:scribe/src/http/server/live_reload.dart';
import 'package:scribe/src/http/server/server_migrations.dart';
import 'package:scribe/src/http/server/shutdown.dart';
import 'package:scribe/src/http/server/static_files.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/process/metrics/metrics_hub.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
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
/// [run] sets the [Environment], the variables of [fileVariables] under
/// those of the process, takes the port from `PORT`, sets the level and
/// the format of the log from `LOG_LEVEL` and `LOG_FORMAT` before any line
/// is written, opens Valkey with `VALKEY_URL`, trusting the authority of
/// `VALKEY_CA_CERT` when set, its pool divided among the isolates, the
/// rate limiter and the cache on it, the keys of the cache under the
/// `prefix` of `VALKEY_URL`, then
/// Postgres with `DATABASE_URL` and the variables that go with it:
/// `DATABASE_CA_CERT`, `DATABASE_ENCRYPTION_KEYS`, `DATABASE_SEARCH_KEY`,
/// `DATABASE_READ_URL` and `DATABASE_DIRECT_URL`, each optional. It then
/// calls [registerModels], opens the mail when `MAIL_URL` is set, the SMS
/// when `SMS_URL` is and the storage when `BUCKET_URL` is, opens `auth`
/// with the [roles] when the project declares one, registers the
/// migrations of what it opened and the project's, by [registerMigrations],
/// in the order of [ServerMigrations], calls [init], opens the queues on `QUEUE_URL` and
/// the [crons], with the sweep of `auth` and the reconciliation of the
/// storage, their pauses and last runs kept in Postgres, migrates the
/// database, starts its
/// reactions, the consumers of the queues and the loop of the crons, and
/// hands over to its [ServerMode]. With a role, the routes run behind the
/// authentication of `auth`, which proves the bearer of an access token.
/// In front of everything, the server answers its health probes under
/// `/_health` and, to the bearer of `METRICS_TOKEN`, the metrics of the
/// whole process on `/_metrics`. A variable that is missing or unusable, such as a certificate that is
/// not PEM or a key that is not 32 bytes, or a service that does not
/// answer, stops it before it listens with a `ConfigurationError` or a
/// [StateError] that names the variable and never quotes its value.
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
  /// A second registration is refused, so a hot reload never calls it
  /// again; [run] calls it once the mail, the storage and `auth` have
  /// registered theirs, so that a migration of the project may reference
  /// `__accounts__`, which those of `auth` create first, and the database
  /// migrates once [init] has run. In a server of several
  /// isolates, the first migrates before the others start, which then find
  /// nothing left to apply.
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

  /// The roles of the accounts of `lib/`, declared with `@auth`.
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
  /// The engine (`SCRIBE_ENGINE=1`) routes a request by itself, so it
  /// takes this list as its table, one route per method of each file with
  /// the bounds of its class, and hands each request to the handler of its
  /// route without matching it again in Dart. A server that gives none is
  /// served through one handler for every request, [routes], as shelf_io
  /// serves it. shelf_io always serves [routes].
  List<ScribeRoute>? scribeRoutes() => null;

  /// The handler of `routes/`: the global middleware around a router that
  /// mounts each folder.
  ///
  /// It is built once each time the server starts listening, never per
  /// request; the per-request scope is opened around it by this class.
  Handler routes();

  /// Starts listening with [handler] on [address] and [port].
  ///
  /// It calls [serve] with `shared: true`, so that every isolate of a
  /// production server binds the same port and the connections spread
  /// among them, and with the cap of concurrent requests of
  /// `MAX_CONCURRENT_REQUESTS`, [defaultMaxConcurrentRequests] when it is
  /// not set. A project whose `main.dart` declares `run` has the generated
  /// server call that instead, to set its own TLS or header, and that
  /// `run` binds with `shared: true` too, or the second isolate cannot
  /// bind and the server stops before it serves.
  ///
  /// The engine (`SCRIBE_ENGINE=1`) does not call it: it starts from
  /// settings read from the environment ([_start]), so the TLS or the
  /// header a `run` of `main.dart` sets do not reach it.
  Future<HttpServer> listen(
    Handler handler,
    InternetAddress address,
    int port,
  ) {
    return serve(
      handler,
      address,
      port,
      shared: true,
      maxConcurrentRequests: _maxConcurrentRequests(Environment.current),
    );
  }

  /// Opens every service, then serves in [mode] until the process ends.
  Future<void> run(ServerMode mode) async {
    final environment = _openEnvironment();
    final port = environment.get<int>('PORT', fallback: mode.fallbackPort);
    final isolates = mode._isolates(environment);
    _maxConcurrentRequests(environment);
    await _open(environment, mode.address, port, isolates: isolates);
    await mode._serve(this, mode.address, port, isolates: isolates);
  }

  /// Opens every service of this isolate in the order [run] describes,
  /// migrates the database, and starts the reactions, the consumers and the
  /// crons, for a server of [isolates] isolates listening on [address] and
  /// [port].
  ///
  /// The log is configured first, in each isolate, since its level and
  /// format are static state of the isolate. The pools to Postgres and
  /// to Valkey are divided among the [isolates], so the process holds the
  /// `pool` of `DATABASE_URL` and of `VALKEY_URL` whatever their number.
  /// The crons keep their pauses and last runs in Postgres (`durable`),
  /// which every server has, so they move with a dump of the database.
  Future<void> _open(
    Environment environment,
    InternetAddress address,
    int port, {
    required int isolates,
  }) async {
    Logger.configureFrom(environment);
    await Valkey.open(
      environment.get<String>('VALKEY_URL'),
      certificateAuthority: environment.get<String?>('VALKEY_CA_CERT'),
      sharedBy: isolates,
    );
    RateLimiter.open();
    CacheCapability.open(prefix: Valkey.client.url.prefix);
    await DatabaseCapability.open(
      environment.get<String>('DATABASE_URL'),
      certificateAuthority: environment.get<String?>('DATABASE_CA_CERT'),
      encryptionKeys: environment.get<String?>('DATABASE_ENCRYPTION_KEYS'),
      searchKey: environment.get<String?>('DATABASE_SEARCH_KEY'),
      readUrl: environment.get<String?>('DATABASE_READ_URL'),
      directUrl: environment.get<String?>('DATABASE_DIRECT_URL'),
      sharedBy: isolates,
    );
    registerModels();
    final mailOpen = _openMail(environment);
    final smsOpen = _openSms(environment);
    final bucketOpen = await _openBucket(environment);
    final authOpen = _openAuth(environment);
    final queuesOpen = mailOpen || smsOpen || queues.isNotEmpty;
    final allCrons = [
      ...crons,
      if (authOpen) AuthCapability.sweep,
      if (bucketOpen) BucketCapability.reconciliation,
    ];
    ServerMigrations(
      mail: mailOpen,
      bucket: bucketOpen,
      auth: authOpen,
      app: registerMigrations,
      queue: queuesOpen,
      cron: allCrons.isNotEmpty,
    ).register();
    await init(address, port);
    if (queuesOpen) {
      await _openQueues(environment, mailOpen: mailOpen, smsOpen: smsOpen);
    }
    if (allCrons.isNotEmpty) {
      CronCapability.open(crons: allCrons, durable: true);
    }
    await DatabaseCapability.migrate();
    DatabaseCapability.start();
    QueueCapability.start();
    if (allCrons.isNotEmpty) CronCapability.start();
  }

  /// Sets [Environment.current] to [fileVariables] under the variables of
  /// the process, and returns it.
  Environment _openEnvironment() {
    return Environment.current = Environment.withFile(fileVariables);
  }

  /// Opens the mail when `MAIL_URL` is set, sending as `MAIL_FROM`, and on
  /// a staging server only to the domains of `MAIL_ALLOW`, and returns
  /// whether it opened.
  ///
  /// A project without `MAIL_URL` sends no email and needs no `MAIL_FROM`.
  bool _openMail(Environment environment) {
    final url = environment.get<String?>('MAIL_URL');
    if (url == null) return false;
    final allow = environment.get<String?>('MAIL_ALLOW');
    SmtpCapability.open(
      url,
      from: environment.get<String>('MAIL_FROM'),
      allow: allow == null ? null : AllowedDomains.parse(allow),
    );
    return true;
  }

  /// Opens the SMS when `SMS_URL` is set, and on a staging server only to
  /// the numbers that start with a prefix of `SMS_ALLOW`, and returns
  /// whether it opened.
  ///
  /// A project without `SMS_URL` sends no SMS, and `auth` sends none of its
  /// codes that way.
  bool _openSms(Environment environment) {
    final url = environment.get<String?>('SMS_URL');
    if (url == null) return false;
    final allow = [
      for (final prefix in environment.get<List<String>>(
        'SMS_ALLOW',
        fallback: const [],
      ))
        if (prefix.trim().isNotEmpty) prefix.trim(),
    ];
    SmsCapability.open(url, allow: allow.isEmpty ? null : allow);
    return true;
  }

  /// Opens the storage when `BUCKET_URL` is set, its public objects read
  /// from `PUBLIC_BUCKET_URL` when given, and returns whether it opened,
  /// so that its reconciliation joins the crons.
  Future<bool> _openBucket(Environment environment) async {
    final url = environment.get<String?>('BUCKET_URL');
    if (url == null) return false;
    await BucketCapability.open(
      url,
      publicUrl: environment.get<String?>('PUBLIC_BUCKET_URL'),
    );
    return true;
  }

  /// Opens `auth` with the [roles] and the settings of [environment] when
  /// the project declares a role, and returns whether it opened.
  ///
  /// It runs after the mail, so that `AuthSettings.from` sees `MAIL_URL`
  /// and asks for `PUBLIC_URL`, and before [init], which may give the
  /// callbacks of `AuthCapability`.
  bool _openAuth(Environment environment) {
    if (roles.isEmpty) return false;
    AuthCapability.open(AuthSettings.from(environment), roles: roles);
    return true;
  }

  /// Opens the queue of the mail when [mailOpen], the queue of the SMS
  /// when [smsOpen], and [queues], on the broker of `QUEUE_URL`.
  ///
  /// `QUEUE_URL` is required when the project has a queue, sends mail or
  /// sends SMS, whose messages wait in a queue; [_open] calls it only
  /// then, so a server without any of them never reads `QUEUE_URL`, since
  /// nothing would be consumed.
  Future<void> _openQueues(
    Environment environment, {
    required bool mailOpen,
    required bool smsOpen,
  }) async {
    await QueueCapability.open(
      environment.get<String>('QUEUE_URL'),
      queues: [
        if (mailOpen) SmtpCapability.queue,
        if (smsOpen) SmsCapability.queue,
        ...queues,
      ],
    );
  }

  /// The cap of concurrent requests of each isolate, read from
  /// `MAX_CONCURRENT_REQUESTS`, [defaultMaxConcurrentRequests] when it is
  /// not set.
  ///
  /// [run] reads it before opening anything, so a value out of 1 to
  /// [_maxRequestCap] stops the server with a `ConfigurationError` that
  /// names the variable; a cap cannot be lifted, since an unbounded server
  /// falls with the burst it cannot answer.
  static int _maxConcurrentRequests(Environment environment) {
    final set = environment.get<int?>('MAX_CONCURRENT_REQUESTS');
    if (set == null) return defaultMaxConcurrentRequests;
    if (set < 1 || set > _maxRequestCap) {
      throw ConfigurationError.invalid(
        'MAX_CONCURRENT_REQUESTS',
        'a whole number from 1 to $_maxRequestCap',
      );
    }
    return set;
  }

  /// The highest `MAX_CONCURRENT_REQUESTS` accepted, 65536 per isolate,
  /// past which the cap would no longer bound the memory of a server.
  static const _maxRequestCap = 65536;

  /// The handler of the whole server: the health probes under `/_health`
  /// ([withHealth]) and the metrics on `/_metrics` ([withMetrics]) first,
  /// then, counted by [requestMetrics], the files of `public/` when
  /// [servesStaticFiles] and [routes] inside the scope of each request,
  /// with the path of alchemy kept from both ([withoutAlchemy]).
  ///
  /// The probes and the scrapes answer before anything else, so no
  /// middleware of the project refuses them and the metrics count only
  /// what the project serves. `METRICS_TOKEN` is read here, each time the
  /// server starts listening.
  ///
  /// With [scanOnce], `public/` is listed once, so a request for a route
  /// never looks at the disk; without it, every request looks, so a file
  /// added during development is served at once.
  ///
  /// The routes, and only them, run behind the protections of scribe, in
  /// this order: [requestScope], so an authentication middleware records
  /// the caller where the owner filter of the tables reads it;
  /// [refusedSocketOpenings], which turns a WebSocket upgrade any
  /// middleware below refused into the close code of its refusal; [cors],
  /// for the origins of `CORS_ORIGINS`; [securityHeaders]; and
  /// [requestDeadline], thirty seconds unless a route or a folder sets
  /// another; then, with a role, the authentication of `auth`, before the
  /// global middleware of the project. The files of `public/` and the
  /// pages of alchemy get none of them: their pages need scripts that the
  /// security headers forbid.
  Handler _handler({required bool scanOnce}) {
    final cascade = Cascade();
    final withFiles = servesStaticFiles
        ? cascade.add(createStaticFileHandler(scanOnce: scanOnce))
        : cascade;
    final project = withoutAlchemy(
      withFiles.add(_protection().addHandler(routes())).handler,
    );
    return withHealth(
      withMetrics(
        const Pipeline().addMiddleware(requestMetrics()).addHandler(project),
      ),
    );
  }

  /// The protections of scribe around the routes, in the order [_handler]
  /// describes, the authentication of `auth` last when a role is declared.
  ///
  /// Each middleware is built once here, so `CORS_ORIGINS` and
  /// `TRUSTED_PROXY_HOPS` are read once, and the [Pipeline] wraps as many
  /// handlers as the engine has routes.
  Pipeline _protection() {
    final scope = const Pipeline()
        .addMiddleware(requestScope())
        .addMiddleware(refusedSocketOpenings())
        .addMiddleware(cors())
        .addMiddleware(securityHeaders())
        .addMiddleware(requestDeadline());
    return roles.isEmpty
        ? scope
        : scope.addMiddleware(AuthCapability.authentication());
  }

  /// Starts serving on [address] and [port], in development, which reads
  /// `public/` on every request and serves alchemy with its API on
  /// [alchemyApi], or in production.
  ///
  /// shelf_io serves through [listen], the handler of [_handler] inside,
  /// with alchemy in front in development ([withAlchemy]). The engine
  /// (`SCRIBE_ENGINE=1`) starts on the table of [_EngineTable], with
  /// settings read from the environment: `MAX_CONCURRENT_REQUESTS`, a cap
  /// per isolate that the engine, which counts for the whole process,
  /// takes [isolates] times, up to the 65536 it accepts, `CORS_ORIGINS`, `TRUSTED_PROXY_HOPS`, the files of `public/` listed
  /// once in production when [servesStaticFiles], without a default
  /// document, and no access log, since the routes keep `requestLogger`.
  /// The engine counts its requests itself, under the names
  /// `requestMetrics()` writes, so that middleware is left out, and the
  /// scrapes of `/_metrics` end with the engine's text
  /// ([MetricsHub.appended]). Throws an [engine.EngineStartError] when the
  /// engine refuses its settings or its table.
  Future<HttpServer> _start(
    InternetAddress address,
    int port, {
    required bool development,
    int isolates = 1,
    int? alchemyApi,
  }) async {
    if (!servesOnEngine()) {
      final handler = _handler(scanOnce: !development);
      return listen(
        development ? withAlchemy(handler, api: alchemyApi) : handler,
        address,
        port,
      );
    }
    final table = _EngineTable.of(
      this,
      development: development,
      alchemyApi: alchemyApi,
    );
    final server = startEngine(
      settings: _engineSettings(
        address,
        port,
        table,
        development: development,
        isolates: isolates,
      ),
      routes: table.routes,
      dispatch: table.dispatch,
      address: address,
    );
    MetricsHub.appended = server.metrics;
    return server;
  }

  /// Serves on [address] and [port] once more after a hot reload, in
  /// development, [running] being the server of the code before it.
  ///
  /// On the engine, a reload that leaves the table and the settings as
  /// they were keeps [running] and hands it the handlers built on the new
  /// code ([EngineHttpServer.swapHandlers]), so the engine does not
  /// restart for a change of code alone and keeps its connections. A
  /// route added or removed, a pattern, a method, a bound of a route or a
  /// setting read from the environment that changed needs a new table:
  /// [running] is closed and an engine started on the same port, which it
  /// can bind at once since the engine sets `SO_REUSEADDR`. Under shelf_io,
  /// [running] is always closed and a server opened on the new code.
  Future<HttpServer> _reload(
    HttpServer? running,
    InternetAddress address,
    int port, {
    int? alchemyApi,
  }) async {
    if (running is EngineHttpServer && servesOnEngine()) {
      final table = _EngineTable.of(
        this,
        development: true,
        alchemyApi: alchemyApi,
      );
      if (running.swapHandlers(
        settings: _engineSettings(address, port, table, development: true),
        routes: table.routes,
        dispatch: table.dispatch,
      )) {
        return running;
      }
    }
    await running?.close(force: true);
    return _start(address, port, development: true, alchemyApi: alchemyApi);
  }

  /// The settings the engine starts with to serve [table] on [address] and
  /// [port], from [isolates] isolates, read from the environment as
  /// [_start] describes.
  engine.EngineSettings _engineSettings(
    InternetAddress address,
    int port,
    _EngineTable table, {
    required bool development,
    int isolates = 1,
  }) {
    final environment = Environment.current;
    return engine.EngineSettings(
      address: address.address,
      port: port,
      maxConcurrentRequests: min(
        _maxConcurrentRequests(environment) * isolates,
        _maxRequestCap,
      ),
      corsOrigins: environment.get<List<String>?>('CORS_ORIGINS'),
      trustedProxyHops: environment.get<int?>('TRUSTED_PROXY_HOPS'),
      staticFiles: servesStaticFiles
          ? engine.EngineStaticFiles(
              'public',
              scanOnce: !development,
              defaultDocument: null,
            )
          : null,
      fallback: table.dispatch.fallback != null,
      accessLog: false,
      metricsPrefix: 'scribe',
    );
  }

  /// Attaches this isolate, one of a production server other than the
  /// first, to the engine the first started, whose native address is
  /// [engineAddress], serving the same table on [address] and [port].
  HttpServer _attach(int engineAddress, InternetAddress address, int port) {
    return attachEngine(
      engineAddress,
      address: address,
      port: port,
      dispatch: _EngineTable.of(this, development: false).dispatch,
    );
  }
}

/// The table a [ScribeServer] serves on the engine: its routes, in the
/// order the engine numbers them, and the dispatch that holds the handler
/// of each in the same order.
///
/// The reserved routes come first, each out of CORS and without the
/// security headers, as they answer outside the protections of scribe:
/// `/_health/live` and `/_health/ready`, then `/_health` and every other
/// path below it, which [withHealth] answers 404 or 405, `/_metrics`
/// ([withMetrics]), and `/_alchemy` and every path below it, which alchemy
/// serves in development ([withAlchemy]) and which answer 404 in
/// production ([withoutAlchemy]). A route of the project with a parameter
/// at its root, such as `/<name>`, never answers them: the engine tries the
/// paths without parameters first, and these patterns before the
/// project's. Then come the routes of
/// [ScribeServer.scribeRoutes], one per method of each, each inside the
/// protections of scribe ([ScribeServer._protection]); a server without
/// them has a fallback instead, its [ScribeServer.routes] inside the
/// same protections, behind the probes, the scrapes and the reserve of
/// alchemy, as shelf_io serves it. Every isolate builds the same table,
/// so a route has the same number in all of them.
///
/// ```dart
/// final table = _EngineTable.of(server, development: false);
/// table.routes.first.pattern; // /_health/live
/// ```
final class _EngineTable {
  /// The table of [routes] answered by [dispatch].
  const _EngineTable(this.routes, this.dispatch);

  /// The table of [server], in development with the API of alchemy on
  /// [alchemyApi], or in production.
  factory _EngineTable.of(
    ScribeServer server, {
    required bool development,
    int? alchemyApi,
  }) {
    Response notFound(RequestContext context) => Router.routeNotFound;
    final health = withHealth(notFound);
    final alchemy = development
        ? withAlchemy(notFound, api: alchemyApi)
        : withoutAlchemy(notFound);
    final reserved = <(engine.EngineRoute, Handler)>[
      (_reserved(const ['GET'], livePath), health),
      (_reserved(const ['GET'], readyPath), health),
      (_reserved(_everyMethod, healthPath), health),
      (_reserved(_everyMethod, '$healthPath/<rest|.*>'), health),
      (_reserved(_everyMethod, metricsPath), withMetrics(notFound)),
      (_reserved(_everyMethod, alchemyPath), alchemy),
      (_reserved(_everyMethod, '$alchemyPath/<rest|.*>'), alchemy),
    ];
    final protection = server._protection();
    final flat = server.scribeRoutes();
    if (flat == null) {
      return _EngineTable(
        [for (final (route, _) in reserved) route],
        EngineDispatch(
          [for (final (_, handler) in reserved) handler],
          fallback: withHealth(
            withMetrics(withoutAlchemy(protection.addHandler(server.routes()))),
          ),
        ),
      );
    }
    final (routes, handlers) = engineTableOf(
      flat,
      wrap: protection.addHandler,
      reserved: reserved,
    );
    return _EngineTable(routes, EngineDispatch(handlers));
  }

  /// The routes of the engine, in the order it numbers them.
  final List<engine.EngineRoute> routes;

  /// The handler of each of [routes], in the same order.
  final EngineDispatch dispatch;

  /// A reserved route on [pattern] for [methods], out of CORS and without
  /// the security headers.
  static engine.EngineRoute _reserved(List<String> methods, String pattern) =>
      engine.EngineRoute(
        methods,
        pattern,
        cors: false,
        securityHeaders: false,
      );

  /// Every method scribe routes, which alchemy and its API may receive.
  static final _everyMethod = [
    for (final method in HttpMethod.values) method.value,
  ];
}

/// How a [ScribeServer] listens once its services are open: reloading in
/// place for `scribe dev`, or on every core and stopping cleanly on a signal
/// for a deployed image.
///
/// The generated `server.dart` passes one to [ScribeServer.run]; the two
/// kinds are the only ones, since the CLI writes no other.
///
/// ```dart
/// Future<void> main() => const App().run(const DevelopmentMode(port: 8080));
/// ```
sealed class ServerMode {
  /// A mode, which holds only its settings.
  const ServerMode();

  /// The address the server listens on.
  InternetAddress get address;

  /// The port used when the environment has no `PORT`.
  int get fallbackPort;

  /// The number of isolates the server serves on, read from [environment].
  int _isolates(Environment environment);

  /// Serves [server] on [address] and [port] from [isolates] isolates, the
  /// services of this one already open.
  Future<void> _serve(
    ScribeServer server,
    InternetAddress address,
    int port, {
    required int isolates,
  });
}

/// The mode of `scribe dev`: the server reloads its code in place when a
/// source file changes, so a request answered after a change runs the new
/// code without the process restarting.
///
/// Each reload sets the environment again from [ScribeServer.fileVariables]
/// and registers the models again, so a changed variable or `fromJson`
/// takes effect, then builds the routes anew. The services opened before
/// stay open. `public/` is read on every request, and alchemy, the
/// development tool of scribe, answers under `/_alchemy/` ([withAlchemy]),
/// in front of the files and the routes. It serves on one
/// isolate whatever `ISOLATES` says, since a reload replaces the code of
/// the isolates the VM service knows, and one isolate keeps a breakpoint
/// and a log in order.
///
/// ```dart
/// const DevelopmentMode(host: '127.0.0.1', port: 8080)
/// ```
final class DevelopmentMode extends ServerMode {
  /// Listens on [host], every address when empty, and on [port] unless
  /// `PORT` is set.
  ///
  /// [alchemyApi] is the port of the loopback address where `scribe dev`
  /// serves the API of alchemy, which the server passes `/_alchemy/api/`
  /// on to ([withAlchemy]).
  const DevelopmentMode({required this.port, this.host = '', this.alchemyApi});

  /// The address `scribe dev --hostname` gave, empty for every address.
  final String host;

  /// The port `scribe dev --port` gave, under `PORT`.
  final int port;

  /// The port of the API of alchemy that `scribe dev` serves, or null when
  /// nothing serves it, so `/_alchemy/api/` answers 503.
  final int? alchemyApi;

  @override
  InternetAddress get address =>
      InternetAddress.tryParse(host) ?? InternetAddress.anyIPv6;

  @override
  int get fallbackPort => port;

  @override
  int _isolates(Environment environment) => 1;

  @override
  Future<void> _serve(
    ScribeServer server,
    InternetAddress address,
    int port, {
    required int isolates,
  }) async {
    reloadInPlace((running) {
      server
        .._openEnvironment()
        ..registerModels();
      return server._reload(running, address, port, alchemyApi: alchemyApi);
    });
  }
}

/// The mode of a deployed image: every address, port 8080 unless `PORT`
/// is set, one isolate per core, and a clean stop on SIGTERM or SIGINT.
///
/// A Dart isolate runs on one core at a time, so a server of one isolate
/// leaves the other cores of its machine idle. This mode serves on the
/// number of isolates `ISOLATES` gives, by default one per processor the
/// process may use (`serverIsolates`), each binding the same port with
/// `shared: true`, so the connections spread among them; `ISOLATES=1`
/// serves on one. The first isolate opens every service and migrates,
/// then starts the others, each of which opens its own services, runs
/// `init` and listens, as one more instance of the server would. Valkey
/// already joins the instances of a project, the crons through their
/// occurrence lock, the queues through their broker, the realtime events
/// through its channels and the rate limits through their counters, so
/// two isolates of a process behave as two instances; the pool of
/// `DATABASE_URL` is divided among them.
///
/// `public/` is listed once at start. Once every isolate listens, it
/// starts watching SIGTERM and SIGINT, so that a signal sent as soon as
/// the address shows is not lost, then prints the address it serves. On
/// the signal, every isolate finishes its requests in flight and closes
/// its services (`shutDown`), and the process ends with 0. An isolate
/// that fails to start stops the server before it prints, with the
/// reason; one that ends while serving ends the process with 1, as an
/// unhandled error ends a server of one isolate.
///
/// ```dart
/// Future<void> main() => const App().run(const ProductionMode());
/// ```
final class ProductionMode extends ServerMode {
  /// The only production mode, with no setting.
  const ProductionMode();

  @override
  InternetAddress get address => InternetAddress.anyIPv6;

  @override
  int get fallbackPort => 8080;

  @override
  int _isolates(Environment environment) => serverIsolates(environment);

  @override
  Future<void> _serve(
    ScribeServer server,
    InternetAddress address,
    int port, {
    required int isolates,
  }) async {
    final metrics = MetricsHub.open();
    final listening = await server._start(
      address,
      port,
      development: false,
      isolates: isolates,
    );
    final others = await _spawnOthers(
      server,
      listening.port,
      isolates,
      metrics,
      engineAddress: listening is EngineHttpServer
          ? listening.engineAddress
          : null,
    );
    final stop = signalled();
    _log.info('listening', fields: {'isolates': others.length + 1});
    stdout.writeln(
      'Running on http://${listening.address.host}:${listening.port}',
    );
    await stop;
    await Future.wait([
      shutDown(listening),
      for (final other in others) other.stop(),
    ]);
    exit(0);
  }

  /// Starts the isolates of [server] other than this one, [isolates] in
  /// all, on [port], each joining the [metrics] hub of this one, and
  /// answers them once each listens: each binds the port itself under
  /// shelf_io, and attaches to the engine this isolate started, at
  /// [engineAddress], under the engine.
  ///
  /// The second starts alone: when it cannot bind the port, because the
  /// `run` of the project's `main.dart` binds without `shared: true`, the
  /// server serves on this isolate alone, with a warning, rather than stop
  /// a project that served before isolates. Its pool stays the share of
  /// [isolates], so the warning says to share the port or set `ISOLATES=1`.
  /// The others then start together.
  static Future<List<_ServerIsolate>> _spawnOthers(
    ScribeServer server,
    int port,
    int isolates,
    SendPort metrics, {
    required int? engineAddress,
  }) async {
    if (isolates == 1) return const [];
    final second = await _ServerIsolate.spawn(
      server,
      port,
      isolates: isolates,
      metrics: metrics,
      engineAddress: engineAddress,
    );
    if (second == null) {
      _log.warning(
        'the port is bound without shared: true, so the server serves on '
        'one isolate with a share of the database pool; bind it with '
        'shared: true in the run of main.dart, or set ISOLATES=1',
        fields: {'isolates': isolates},
      );
      return const [];
    }
    final rest = await Future.wait([
      for (var index = 2; index < isolates; index++)
        _ServerIsolate.spawn(
          server,
          port,
          isolates: isolates,
          metrics: metrics,
          engineAddress: engineAddress,
        ),
    ]);
    return [second, for (final other in rest) ?other];
  }
}

/// The log of the server, whose lines carry the scope `server`.
const _log = Logger('server');

/// What an isolate of the server reports when it cannot bind the port,
/// because the first bound it without `shared: true`.
const _unshared = 'unshared';

/// An isolate of a production server other than the first, seen from the
/// first: started by [spawn], stopped by [stop].
///
/// It reports on one port: the port it takes its stop on once it listens,
/// an error it did not catch, and its end. An error before it listens
/// fails [spawn]; an end that [stop] did not ask for ends the process with
/// 1, so the platform starts a new one rather than leave a server serving
/// on fewer cores than it was given.
///
/// ```dart
/// final hub = MetricsHub.open();
/// final other = await _ServerIsolate.spawn(
///   server,
///   8080,
///   isolates: 4,
///   metrics: hub,
/// );
/// await other?.stop();
/// ```
final class _ServerIsolate {
  /// An isolate not started yet.
  _ServerIsolate._();

  /// Starts an isolate that opens the services of [server] for a server of
  /// [isolates] isolates, joins the [metrics] hub of the first isolate and
  /// listens on [port], or attaches to the engine at [engineAddress] when
  /// the first isolate serves on the engine, and completes once it
  /// listens.
  ///
  /// Answers null when the isolate could not bind [port], which the first
  /// isolate bound without `shared: true`; the isolate has then closed its
  /// services and ended. Throws the error the isolate stopped on, as a
  /// [RemoteError], when it does not get to listen for another reason.
  static Future<_ServerIsolate?> spawn(
    ScribeServer server,
    int port, {
    required int isolates,
    required SendPort metrics,
    int? engineAddress,
  }) async {
    final other = _ServerIsolate._();
    other._events.listen(other._receive);
    final events = other._events.sendPort;
    await Isolate.spawn(
      _serveIsolate,
      (server, port, isolates, metrics, events, engineAddress),
      onError: events,
      onExit: events,
      debugName: 'server',
    );
    final commands = await other._listening.future;
    if (commands == null) return null;
    other._commands = commands;
    return other;
  }

  /// The port the isolate reports on.
  final _events = ReceivePort();

  /// Completes with the port the isolate takes its stop on, once it
  /// listens, with null when it could not bind the port, or with the error
  /// it stopped on before.
  final _listening = Completer<SendPort?>();

  /// Completes when the isolate has ended.
  final _ended = Completer<void>();

  /// The port the isolate takes its stop on.
  late final SendPort _commands;

  /// Whether the isolate got to listen, so that its end is not a failure
  /// to start.
  var _listened = false;

  /// Whether [stop] was called, so that the end of the isolate is expected.
  var _stopping = false;

  /// Tells the isolate to shut down, and completes once it has ended.
  Future<void> stop() {
    _stopping = true;
    _commands.send(null);
    return _ended.future;
  }

  /// Takes one report of the isolate: its port once it listens, [_unshared]
  /// when it cannot bind the port, an error as a list of its text and its
  /// stack, or null at its end.
  void _receive(Object? message) {
    switch (message) {
      case final SendPort commands:
        _listened = true;
        _listening.complete(commands);
      case _unshared:
        _listening.complete(null);
      case [final String error, final String stack]:
        final failure = RemoteError(error, stack);
        if (!_listening.isCompleted) {
          _listening.completeError(failure, failure.stackTrace);
        } else {
          _log.error(
            'an isolate of the server failed',
            error: failure,
            stackTrace: failure.stackTrace,
          );
        }
      case null:
        _events.close();
        _ended.complete();
        if (!_listening.isCompleted) {
          _listening.completeError(
            StateError('an isolate of the server ended before it listened'),
          );
        } else if (_listened && !_stopping) {
          _log.error('an isolate of the server ended, so the process ends');
          exit(1);
        }
    }
  }
}

/// The body of an isolate [_ServerIsolate.spawn] starts: it opens the
/// services of the server for itself, joins the metrics hub of the first
/// isolate, so a scrape that lands here reads the whole process, listens
/// on the port, or attaches to the engine of the first isolate when the
/// last field of [start] gives its address, sends the port it takes its
/// stop on through the fifth field of [start], and on the stop
/// shuts down as the first isolate does, then ends.
///
/// When the port cannot be bound, it sends [_unshared] instead, closes
/// what it opened and ends.
///
/// The environment is read again, from the variables of the process and
/// the file the server was built with, so it is the same as the first
/// isolate's.
Future<void> _serveIsolate(
  (ScribeServer, int, int, SendPort, SendPort, int?) start,
) async {
  final (server, port, isolates, metrics, events, engineAddress) = start;
  const mode = ProductionMode();
  final environment = server._openEnvironment();
  await server._open(environment, mode.address, port, isolates: isolates);
  MetricsHub.join(metrics);
  final HttpServer listening;
  try {
    listening = engineAddress == null
        ? await server.listen(
            server._handler(scanOnce: true),
            mode.address,
            port,
          )
        : server._attach(engineAddress, mode.address, port);
  } on SocketException {
    events.send(_unshared);
    await closeServices();
    Isolate.exit();
  }
  final commands = ReceivePort();
  events.send(commands.sendPort);
  await commands.first;
  await shutDown(listening);
  Isolate.exit();
}
