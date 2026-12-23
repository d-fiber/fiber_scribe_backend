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

import 'package:engine/engine.dart' as engine;
import 'package:meta/meta.dart';

import '../http/alchemy/alchemy.dart';
import '../http/messages/method.dart';
import '../http/runtime.dart';
import 'scribe_server.dart';
import 'server_boot.dart';

/// The table a [ScribeServer] serves on the engine: its routes, in the
/// order the engine numbers them, and the dispatch that holds the handler
/// of each in the same order.
///
/// The reserved routes come first, each out of CORS and without the
/// security headers, as they answer outside the protections of scribe:
/// `/_health/live` and `/_health/ready`, then `/_health` and every other
/// path below it, and `/_metrics`, which the engine answers itself
/// ([engine.EngineAnswer]: the probes, their 404 and 405, and the scrape
/// behind `METRICS_TOKEN`), so the handler the dispatch holds for them is
/// never called, and `/_alchemy` and every path below it, which alchemy
/// serves in development ([withAlchemy]) and which answer 404 in
/// production. A route of the project with a parameter
/// at its root, such as `/<name>`, never answers them: the engine tries the
/// paths without parameters first, and these patterns before the
/// project's. Then come the routes of
/// [ScribeServer.scribeRoutes], one per method of each, each inside the
/// protections of scribe ([ServerBoot.protection]); a server without
/// them has a fallback instead, its [ScribeServer.routes] inside the
/// same protections, which the engine reaches for every path the reserved
/// routes do not hold. Every isolate builds the same table,
/// so a route has the same number in all of them.
///
/// ```dart
/// final table = EngineTable.of(ServerBoot(server), development: false);
/// table.routes.first.pattern; // /_health/live
/// ```
@internal
final class EngineTable {
  /// The table of [routes] answered by [dispatch].
  const EngineTable(this.routes, this.dispatch);

  /// The table of the server of [boot], in development with alchemy served from
  /// [alchemySite] and its API on [alchemyApi], or in production.
  factory EngineTable.of(
    ServerBoot boot, {
    required bool development,
    int? alchemyApi,
    String? alchemySite,
  }) {
    Response notFound(RequestContext context) => RouteTable.routeNotFound;
    final alchemy = development ? withAlchemy(notFound, api: alchemyApi, site: alchemySite) : notFound;
    final reserved = [
      EngineEntry(_answered(const ['GET'], _livePath, engine.EngineAnswer.health), handler: notFound),
      EngineEntry(_answered(const ['GET'], _readyPath, engine.EngineAnswer.health), handler: notFound),
      EngineEntry(_answered(_everyMethod, _healthPath, engine.EngineAnswer.health), handler: notFound),
      EngineEntry(_answered(_everyMethod, '$_healthPath/<rest|.*>', engine.EngineAnswer.health), handler: notFound),
      EngineEntry(_answered(_everyMethod, _metricsPath, engine.EngineAnswer.metrics), handler: notFound),
      EngineEntry(_reserved(_everyMethod, alchemyPath), handler: alchemy),
      EngineEntry(_reserved(_everyMethod, '$alchemyPath/<rest|.*>'), handler: alchemy),
    ];
    final protection = boot.protection();
    final flat = boot.server.scribeRoutes();
    if (flat == null) {
      return EngineTable(
        [for (final entry in reserved) entry.route],
        EngineDispatch(
          [for (final entry in reserved) entry.handler],
          fallback: protection.addHandler(boot.server.routes()),
        ),
      );
    }
    final table = engineTableOf(
      flat,
      wrap: protection.addHandler,
      reserved: reserved,
    );
    return EngineTable(table.routes, EngineDispatch(table.handlers));
  }

  /// The routes of the engine, in the order it numbers them.
  final List<engine.EngineRoute> routes;

  /// The handler of each of [routes], in the same order.
  final EngineDispatch dispatch;

  /// A reserved route on [pattern] for [methods], out of CORS and without
  /// the security headers.
  static engine.EngineRoute _reserved(List<String> methods, String pattern) =>
      engine.EngineRoute(methods, pattern, cors: false, securityHeaders: false);

  /// A reserved route on [pattern] for [methods] that the engine answers
  /// itself with [answer], out of CORS and without the security headers,
  /// taking no body at all.
  ///
  /// A probe and a scrape read no body, yet the engine reads a small one
  /// before it answers: with the default bound, a client that announces a
  /// body and sends one byte of it held the connection for the whole body
  /// deadline, thirty seconds, on a path anyone may reach without a token.
  /// A bound of zero bytes answers such a request 413 at once.
  static engine.EngineRoute _answered(
    List<String> methods,
    String pattern,
    engine.EngineAnswer answer,
  ) => engine.EngineRoute(
    methods,
    pattern,
    cors: false,
    securityHeaders: false,
    maxBodyBytes: 0,
    answer: answer,
  );

  /// The path under which the engine answers the health probes.
  static const _healthPath = '/_health';

  /// The path of the liveness probe.
  static const _livePath = '$_healthPath/live';

  /// The path of the readiness probe.
  static const _readyPath = '$_healthPath/ready';

  /// The path of the metrics scrape.
  static const _metricsPath = '/_metrics';

  /// Every method scribe routes, which alchemy and its API may receive.
  static final _everyMethod = [
    for (final method in HttpMethod.values) method.value,
  ];
}
