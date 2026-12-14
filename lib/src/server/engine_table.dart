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
import 'package:scribe/src/http/alchemy/alchemy.dart';
import 'package:scribe/src/http/health/health.dart';
import 'package:scribe/src/http/messages/method.dart';
import 'package:scribe/src/http/metrics/metrics_endpoint.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/server/scribe_server.dart';
import 'package:scribe/src/server/server_boot.dart';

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
    Response notFound(RequestContext context) => Router.routeNotFound;
    final health = withHealth(notFound);
    final alchemy = development
        ? withAlchemy(notFound, api: alchemyApi, site: alchemySite)
        : notFound;
    final reserved = <(engine.EngineRoute, Handler)>[
      (_reserved(const ['GET'], livePath, bodiless: true), health),
      (_reserved(const ['GET'], readyPath, bodiless: true), health),
      (_reserved(_everyMethod, healthPath, bodiless: true), health),
      (
        _reserved(_everyMethod, '$healthPath/<rest|.*>', bodiless: true),
        health,
      ),
      (
        _reserved(_everyMethod, metricsPath, bodiless: true),
        withMetrics(notFound),
      ),
      (_reserved(_everyMethod, alchemyPath), alchemy),
      (_reserved(_everyMethod, '$alchemyPath/<rest|.*>'), alchemy),
    ];
    final protection = boot.protection();
    final flat = boot.server.scribeRoutes();
    if (flat == null) {
      return EngineTable(
        [for (final (route, _) in reserved) route],
        EngineDispatch(
          [for (final (_, handler) in reserved) handler],
          fallback: protection.addHandler(boot.server.routes()),
        ),
      );
    }
    final (routes, handlers) = engineTableOf(
      flat,
      wrap: protection.addHandler,
      reserved: reserved,
    );
    return EngineTable(routes, EngineDispatch(handlers));
  }

  /// The routes of the engine, in the order it numbers them.
  final List<engine.EngineRoute> routes;

  /// The handler of each of [routes], in the same order.
  final EngineDispatch dispatch;

  /// A reserved route on [pattern] for [methods], out of CORS and without
  /// the security headers, taking no body at all when [bodiless].
  ///
  /// A probe and a scrape read no body, yet the engine reads a small one
  /// before the request reaches Dart: with the default bound, a client
  /// that announces a body and sends one byte of it held the connection
  /// for the whole body deadline, thirty seconds, on a path anyone may
  /// reach without a token. A bound of zero bytes answers such a request
  /// 413 at once.
  static engine.EngineRoute _reserved(
    List<String> methods,
    String pattern, {
    bool bodiless = false,
  }) => engine.EngineRoute(
    methods,
    pattern,
    cors: false,
    securityHeaders: false,
    maxBodyBytes: bodiless ? 0 : null,
  );

  /// Every method scribe routes, which alchemy and its API may receive.
  static final _everyMethod = [
    for (final method in HttpMethod.values) method.value,
  ];
}
