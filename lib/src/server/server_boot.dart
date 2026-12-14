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
import 'dart:math';

import 'package:engine/engine.dart' as engine;
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/messages/sms/sms_capability.dart';
import 'package:scribe/src/capabilities/messages/smtp/address/allowed_domains.dart';
import 'package:scribe/src/capabilities/messages/smtp/smtp_capability.dart';
import 'package:scribe/src/capabilities/primitives/cron/cron_capability.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/auth_settings.dart';
import 'package:scribe/src/capabilities/storage/bucket/bucket_capability.dart';
import 'package:scribe/src/capabilities/storage/cache/cache_capability.dart';
import 'package:scribe/src/capabilities/storage/database/database_capability.dart';
import 'package:scribe/src/clients/valkey/valkey.dart';
import 'package:scribe/src/http/middleware/request_scope_middleware.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/process/config/sealed_environment.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/process/metrics/metrics.dart';
import 'package:scribe/src/server/engine_table.dart';
import 'package:scribe/src/server/scribe_server.dart';
import 'package:scribe/src/server/server_migrations.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// What a [ScribeServer] does once [ScribeServer.run] is called: it sets
/// the environment, opens the services of an isolate, and starts, reloads
/// or attaches the engine that serves its routes.
///
/// The server a project generates overrides only what the project
/// declares, so the steps that are the same for every project live here,
/// out of the class a project extends: none of them is a member it could
/// override by mistake. Each isolate of a production server builds its
/// own, on the server it was sent.
///
/// ```dart
/// final boot = ServerBoot(server);
/// final environment = boot.openEnvironment();
/// await boot.open(environment, address, 8080, isolates: 1);
/// final listening = await boot.start(address, 8080, development: false);
/// ```
@internal
final class ServerBoot {
  /// The steps of [server].
  const ServerBoot(this.server);

  /// The server of the project, whose members say what it declares.
  final ScribeServer server;

  /// Opens every service of this isolate in the order
  /// [ScribeServer.run] describes,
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
  Future<void> open(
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
    server.registerModels();
    final mailOpen = _openMail(environment);
    final smsOpen = _openSms(environment);
    final bucketOpen = await _openBucket(environment);
    final authOpen = _openAuth(environment);
    final queuesOpen = mailOpen || smsOpen || server.queues.isNotEmpty;
    final allCrons = [
      ...server.crons,
      if (authOpen) AuthCapability.sweep,
      if (bucketOpen) BucketCapability.reconciliation,
    ];
    ServerMigrations(
      mail: mailOpen,
      bucket: bucketOpen,
      auth: authOpen,
      app: server.registerMigrations,
      queue: queuesOpen,
      cron: allCrons.isNotEmpty,
    ).register();
    await server.init(address, port);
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

  /// Sets [Environment.current] to [ScribeServer.fileVariables] under the
  /// variables of the process, both over the sealed values of
  /// `environment.sealed.json` opened with the key of the environment
  /// ([sealedVariables]), and returns it.
  ///
  /// The key is read from the process, then from [ScribeServer.fileVariables].
  Environment openEnvironment() {
    final sealed = sealedVariables({
      ...server.fileVariables,
      ...Platform.environment,
    });
    return Environment.current = Environment.withFile(
      server.fileVariables,
      sealed: sealed,
    );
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

  /// Opens `auth` with the [ScribeServer.roles] and the settings of
  /// [environment] when the project declares a role, and returns whether it
  /// opened.
  ///
  /// It runs after the mail, so that `AuthSettings.from` sees `MAIL_URL` and
  /// asks for `PUBLIC_URL`, and before [ScribeServer.init], which may give the
  /// callbacks of `AuthCapability`.
  bool _openAuth(Environment environment) {
    if (server.roles.isEmpty) return false;
    AuthCapability.open(AuthSettings.from(environment), roles: server.roles);
    return true;
  }

  /// Opens the queue of the mail when [mailOpen], the queue of the SMS
  /// when [smsOpen], and [ScribeServer.queues], on the broker of `QUEUE_URL`.
  ///
  /// `QUEUE_URL` is required when the project has a queue, sends mail or
  /// sends SMS, whose messages wait in a queue; [open] calls it only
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
        ...server.queues,
      ],
    );
  }

  /// The cap of concurrent requests of each isolate, read from
  /// `MAX_CONCURRENT_REQUESTS`, [defaultMaxConcurrentRequests] when it is
  /// not set.
  ///
  /// [ScribeServer.run] reads it before opening anything, so a value out of 1
  /// to [_maxRequestCap] stops the server with a `ConfigurationError` that
  /// names the variable; a cap cannot be lifted, since an unbounded server
  /// falls with the burst it cannot answer.
  static int maxConcurrentRequests(Environment environment) {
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

  /// The middleware of scribe around each route, in this order:
  /// [requestScope], so an authentication middleware records the caller
  /// where the owner filter of the tables reads it;
  /// [refusedSocketOpenings], which turns a WebSocket upgrade any
  /// middleware below refused into the close code of its refusal; then,
  /// with a role, the authentication of `auth`, before the global
  /// middleware of the project.
  ///
  /// CORS, the security headers and the deadline of a route are the
  /// engine's, which sets them from [_engineSettings] and from the class of
  /// each route (`engineRoutesOf`). Each middleware is built once here, so
  /// `TRUSTED_PROXY_HOPS` is read once, and the [Pipeline] wraps as many
  /// handlers as the engine has routes.
  Pipeline protection() {
    final scope = const Pipeline()
        .addMiddleware(requestScope())
        .addMiddleware(refusedSocketOpenings());
    return server.roles.isEmpty
        ? scope
        : scope.addMiddleware(AuthCapability.authentication());
  }

  /// Starts serving on [address] and [port], in development, which reads
  /// `public/` on every request and serves alchemy from [alchemySite] with
  /// its API on [alchemyApi], or in production.
  ///
  /// The engine starts on the table of [EngineTable], with settings read from
  /// the environment: `MAX_CONCURRENT_REQUESTS`, a cap per isolate that the
  /// engine, which counts for the whole process, takes [isolates] times, up to
  /// the 65536 it accepts; `CORS_ORIGINS`, the origins whose pages may call the
  /// routes, the preflight of a path no route serves refused;
  /// `TRUSTED_PROXY_HOPS`; the files of `public/`, listed once in production
  /// when [ScribeServer.servesStaticFiles], without a default document; and no
  /// access log, since the routes keep `requestLogger`. The engine counts its
  /// requests itself, as `scribe_http_requests_total` and
  /// `scribe_http_request_duration_seconds` by route, and the scrapes of
  /// `/_metrics` end with its text ([Metrics.appended]). Throws an
  /// [engine.EngineStartError] when the engine refuses its settings or its
  /// table.
  Future<EngineHttpServer> start(
    InternetAddress address,
    int port, {
    required bool development,
    int isolates = 1,
    int? alchemyApi,
    String? alchemySite,
  }) async {
    final table = EngineTable.of(
      this,
      development: development,
      alchemyApi: alchemyApi,
      alchemySite: alchemySite,
    );
    final listening = startEngine(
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
    Metrics.appended = listening.metrics;
    return listening;
  }

  /// Serves on [address] and [port] once more after a hot reload, in
  /// development, [running] being the server of the code before it.
  ///
  /// A reload that leaves the table and the settings as they were keeps
  /// [running] and hands it the handlers built on the new code
  /// ([EngineHttpServer.swapHandlers]), so the engine does not restart for a
  /// change of code alone and keeps its connections. A route added or removed,
  /// a pattern, a method, a bound of a route or a setting read from the
  /// environment that changed needs a new table: [running] is closed and an
  /// engine started on the same port, which it can bind at once since the
  /// engine sets `SO_REUSEADDR`.
  Future<HttpServer> reload(
    HttpServer? running,
    InternetAddress address,
    int port, {
    int? alchemyApi,
    String? alchemySite,
  }) async {
    if (running is EngineHttpServer) {
      final table = EngineTable.of(
        this,
        development: true,
        alchemyApi: alchemyApi,
        alchemySite: alchemySite,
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
    return start(
      address,
      port,
      development: true,
      alchemyApi: alchemyApi,
      alchemySite: alchemySite,
    );
  }

  /// The settings the engine starts with to serve [table] on [address] and
  /// [port], from [isolates] isolates, read from the environment as
  /// [start] describes.
  engine.EngineSettings _engineSettings(
    InternetAddress address,
    int port,
    EngineTable table, {
    required bool development,
    int isolates = 1,
  }) {
    final environment = Environment.current;
    return engine.EngineSettings(
      address: address.address,
      port: port,
      maxConcurrentRequests: min(
        maxConcurrentRequests(environment) * isolates,
        _maxRequestCap,
      ),
      corsOrigins: environment.get<List<String>?>('CORS_ORIGINS'),
      trustedProxyHops: environment.get<int?>('TRUSTED_PROXY_HOPS'),
      staticFiles: server.servesStaticFiles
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
  EngineHttpServer attach(
    int engineAddress,
    InternetAddress address,
    int port,
  ) {
    return attachEngine(
      engineAddress,
      address: address,
      port: port,
      dispatch: EngineTable.of(this, development: false).dispatch,
    );
  }
}
