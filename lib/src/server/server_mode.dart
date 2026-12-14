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

import 'package:meta/meta.dart';
import 'package:scribe/src/http/alchemy/alchemy.dart';
import 'package:scribe/src/http/middleware/trusted_origins.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/server/isolate_count.dart';
import 'package:scribe/src/server/live_reload.dart';
import 'package:scribe/src/server/scribe_server.dart';
import 'package:scribe/src/server/server_boot.dart';
import 'package:scribe/src/server/server_isolate.dart';
import 'package:scribe/src/server/shutdown.dart';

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

  /// Serves the server of [boot] on [address] and [port] from [isolates]
  /// isolates, the services of this one already open.
  Future<void> _serve(
    ServerBoot boot,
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
  /// on to, and [alchemySite] the folder of the compiled site of alchemy,
  /// `alchemy/site/compiled/` of the scribe repository ([withAlchemy]).
  const DevelopmentMode({
    required this.port,
    this.host = '',
    this.alchemyApi,
    this.alchemySite,
  });

  /// The address `scribe dev --hostname` gave, empty for every address.
  final String host;

  /// The port `scribe dev --port` gave, under `PORT`.
  final int port;

  /// The port of the API of alchemy that `scribe dev` serves, or null when
  /// nothing serves it, so `/_alchemy/api/` answers 503.
  final int? alchemyApi;

  /// The folder of the compiled site of alchemy that `scribe dev` gives,
  /// or null when it gives none, so the server serves no alchemy.
  final String? alchemySite;

  @override
  InternetAddress get address =>
      InternetAddress.tryParse(host) ?? InternetAddress.anyIPv6;

  @override
  int get fallbackPort => port;

  @override
  int _isolates(Environment environment) => 1;

  @override
  Future<void> _serve(
    ServerBoot boot,
    InternetAddress address,
    int port, {
    required int isolates,
  }) async {
    reloadInPlace((running) {
      boot.openEnvironment();
      boot.server.registerModels();
      return boot.reload(
        running,
        address,
        port,
        alchemyApi: alchemyApi,
        alchemySite: alchemySite,
      );
    });
  }
}

/// The mode of a deployed image: every address, port 8080 unless `PORT`
/// is set, one isolate per core, and a clean stop on SIGTERM or SIGINT.
///
/// A Dart isolate runs on one core at a time, so a server of one isolate
/// leaves the other cores of its machine idle. This mode serves on the
/// number of isolates `ISOLATES` gives, by default one per processor the
/// process may use (`serverIsolates`); `ISOLATES=1` serves on one. The
/// first isolate opens every service, migrates and starts the engine,
/// whose first worker it is, then starts the others, each of which opens
/// its own services, runs `init` and attaches to the engine as one more
/// worker, as one more instance of the server would; the engine hands
/// each request to the worker that holds the fewest. Valkey already joins
/// the instances of a project, the crons through their occurrence lock,
/// the queues through their broker, the realtime events through its
/// channels and the rate limits through their counters, so two isolates
/// of a process behave as two instances; the pool of `DATABASE_URL` is
/// divided among them.
///
/// `public/` is listed once at start. Once every isolate serves, it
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
    ServerBoot boot,
    InternetAddress address,
    int port, {
    required int isolates,
  }) async {
    final listening = await boot.start(
      address,
      port,
      development: false,
      isolates: isolates,
    );
    final others = await Future.wait([
      for (var index = 1; index < isolates; index++)
        ServerIsolate.spawn(
          boot.server,
          listening.port,
          isolates: isolates,
          engineAddress: listening.engineAddress,
        ),
    ]);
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
}

/// The log of the server, whose lines carry the scope `server`.
const _log = Logger('server');

/// Opens every service of [server], then serves it in [mode] until the
/// process ends: what [ScribeServer.run] does.
///
/// The settings of the engine are checked first, so that a
/// `MAX_CONCURRENT_REQUESTS` out of bounds, or a `CORS_ORIGINS` that is
/// not a list of origins, stops the server with a `ConfigurationError`
/// that names the variable, before a service opens or a migration runs.
///
/// ```dart
/// await runServer(const App(), const ProductionMode());
/// ```
@internal
Future<void> runServer(ScribeServer server, ServerMode mode) async {
  final boot = ServerBoot(server);
  final environment = boot.openEnvironment();
  final port = environment.get<int>('PORT', fallback: mode.fallbackPort);
  final isolates = mode._isolates(environment);
  ServerBoot.maxConcurrentRequests(environment);
  TrustedOrigins.fromEnvironment();
  await boot.open(environment, mode.address, port, isolates: isolates);
  await mode._serve(boot, mode.address, port, isolates: isolates);
}
