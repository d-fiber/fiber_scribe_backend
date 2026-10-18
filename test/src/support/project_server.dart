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
import 'dart:isolate';
import 'dart:math';

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/postgres_state_store.dart';
import 'package:scribe/src/capabilities/primitives/cron/state/state_store.dart';
import 'package:scribe/src/capabilities/storage/cache/drivers/valkey_cache_store.dart';
import 'package:scribe/src/clients/postgres/database/database.dart';

final class _Ping extends JsonModel {
  const _Ping();

  // ignore: avoid_unused_constructor_parameters
  factory _Ping.fromJson(Map<String, Object?> json) => const _Ping();

  @override
  Map<String, Object?> toJson() => const {};
}

final _ping = QueueClientBuilder<_Ping>('ping')..handle((message) async {});

final _isolate = Random.secure().nextInt(1 << 32);

List<String> _ownersBeforeProject = const [];

final class _Isolate extends Get<void> {
  @override
  Future<Result<int>> call(RequestContext<void> context) async => Ok(_isolate);
}

final class _Slow extends Get<void> {
  @override
  Future<Result<int>> call(RequestContext<void> context) async {
    final first = Isolate.current.debugName == 'main';
    await Future<void>.delayed(Duration(seconds: first ? 1 : 2));
    return Ok(_isolate);
  }
}

final class _State extends Get<void> {
  @override
  Future<Result<Map<String, Object?>>> call(
    RequestContext<void> context,
  ) async {
    final queues = (await QueueCapability.status()).keys.toList()..sort();
    return Ok({
      'bucket': _bucketOpen(),
      'queues': queues,
    });
  }

  bool _bucketOpen() {
    try {
      BucketCapability.store;
      return true;
      // ignore: avoid_catching_errors
    } on BindingError {
      return false;
    }
  }
}

final class _Migrations extends Get<void> {
  @override
  Future<Result<Map<String, Object?>>> call(
    RequestContext<void> context,
  ) async => Ok({'ownersBeforeProject': _ownersBeforeProject});
}

final class _Wiring extends Get<void> {
  @override
  Future<Result<Map<String, Object?>>> call(
    RequestContext<void> context,
  ) async => Ok({
    'reconciles': _hasCron('bucket-reconcile'),
    'durableCrons': StateStore.current is PostgresStateStore,
    'cachePrefix': (CacheStore.current as ValkeyCacheStore).prefix,
  });

  bool _hasCron(String name) {
    try {
      return CronCapability.find(name) != null;
      // ignore: avoid_catching_errors
    } on StateError {
      return false;
    }
  }
}

final class _Database extends Get<void> {
  @override
  Future<Result<Map<String, Object?>>> call(
    RequestContext<void> context,
  ) async {
    final replica = await Postgres.readSession(
      fromReplica: true,
    ).execute("SELECT current_setting('application_name') AS name");
    return Ok({
      'replica': replica.single.toColumnMap()['name'],
      'encryption': ColumnKeys.configured,
      'search': SearchKey.configured,
    });
  }
}

final _member = AuthClientBuilder('member');

final class _Auth extends Get<void> {
  @override
  Future<Result<Map<String, Object?>>> call(
    RequestContext<void> context,
  ) async => Ok({'sweep': _sweeps(), 'caller': context.caller.account?.role});

  bool _sweeps() {
    try {
      return CronCapability.find('auth-sweep') != null;
      // ignore: avoid_catching_errors
    } on StateError {
      return false;
    }
  }
}

final class _App extends ScribeServer {
  const _App({
    required this.declaresQueue,
    required this.declaresRole,
    required this.unshared,
    this.migrationOwner,
  });

  final bool declaresQueue;

  final bool declaresRole;

  final bool unshared;

  final String? migrationOwner;

  @override
  void registerModels() => Models.register<_Ping>(_Ping.fromJson);

  @override
  void registerMigrations() {
    final owner = migrationOwner;
    if (owner == null) return;
    _ownersBeforeProject = Migrations.registered.keys.toList();
    Migrations.register(owner, [
      Migration('create_runs', 'CREATE TABLE "$owner" AS SELECT 1 AS run'),
    ]);
  }

  @override
  List<QueueClient<JsonModel>> get queues => [if (declaresQueue) _ping];

  @override
  List<AuthClient> get roles => [if (declaresRole) _member];

  @override
  Future<HttpServer> listen(
    Handler handler,
    InternetAddress address,
    int port,
  ) => unshared
      ? serve(handler, address, port)
      : super.listen(handler, address, port);

  @override
  List<ScribeRoute> scribeRoutes() => [
    ScribeRoute('/state', Endpoints([_State()])),
    ScribeRoute('/migrations', Endpoints([_Migrations()])),
    ScribeRoute('/auth', Endpoints([_Auth()])),
    ScribeRoute('/database', Endpoints([_Database()])),
    ScribeRoute('/wiring', Endpoints([_Wiring()])),
    ScribeRoute('/isolate', Endpoints([_Isolate()])),
    ScribeRoute('/slow', Endpoints([_Slow()])),
    ScribeRoute('/<name>', Endpoints([_Isolate()])),
  ];

  @override
  Handler routes() => RouteTable(scribeRoutes()).call;
}

Future<void> main(List<String> arguments) {
  final migrate = arguments.indexOf('--migrate');
  final app = _App(
    declaresQueue: arguments.contains('--queue'),
    declaresRole: arguments.contains('--role'),
    unshared: arguments.contains('--unshared'),
    migrationOwner: migrate < 0 ? null : arguments[migrate + 1],
  );
  return app.run(const ProductionMode());
}
