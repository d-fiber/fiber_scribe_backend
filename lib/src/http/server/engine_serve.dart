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

part of '../runtime.dart';

/// Whether this process serves through the engine of `scribe/core/`
/// rather than shelf_io: `SCRIBE_ENGINE=1` in the environment of the
/// server, or in the process when no environment is open, as in a test.
///
/// shelf_io stays the default while the engine path is new: both serve
/// the same routes, and the switch lets a deployment, or a run of the
/// suite, take the engine without a change of code.
///
/// ```dart
/// // SCRIBE_ENGINE=1 dart run bin/server.dart
/// servesOnEngine(); // true
/// ```
@internal
bool servesOnEngine() =>
    (Environment.lookup<String>(engineSwitch) ??
        Platform.environment[engineSwitch]) ==
    '1';

/// The variable that turns the engine on, [servesOnEngine].
@internal
const engineSwitch = 'SCRIBE_ENGINE';

/// The identifier the engine gives a request no route of its table
/// matched, which reaches the host only when the server was started with
/// `fallback`: `RouteId::FALLBACK`, the largest `u32`.
const _fallbackRoute = 0xFFFFFFFF;

/// The handlers of the routes an engine serves, by the identifier the
/// engine gives each route, and what answers a request no route matched.
///
/// The engine routes every request itself, so a request reaches the
/// handler of its route at once, through [call]: the identifier of the
/// route is the index of its [engine.EngineRoute] in the list the server
/// started with, and [handlers] holds the handler of each in the same
/// order. It counts the requests it holds, [inFlight], which an isolate
/// waits on before it lets go of its worker.
///
/// A request that opens a WebSocket goes to its handler as any other: the
/// upgrade of scribe accepts the socket the engine checked and throws a
/// [shelf.HijackException], as under shelf_io, after which the request is
/// answered already.
///
/// ```dart
/// final dispatch = EngineDispatch([(context) => Response(body: 'hi')]);
/// EngineServer.start(routes: [EngineRoute(['GET'], '/')], onRequest: dispatch.guarded);
/// ```
@internal
final class EngineDispatch {
  /// The dispatch of [handlers], one per route of the engine's table, and
  /// of [fallback], for the requests no route matched.
  EngineDispatch(this._handlers, {Handler? fallback}) : _fallback = fallback;

  /// The handler of each route, in the order of the engine's table.
  List<Handler> get handlers => _handlers;

  /// The handlers behind [handlers], which [adopt] replaces.
  List<Handler> _handlers;

  /// The handler of a request no route matched, or null when the engine
  /// answers those itself.
  Handler? get fallback => _fallback;

  /// The handler behind [fallback], which [adopt] replaces.
  Handler? _fallback;

  /// Answers the requests that arrive from now on with the handlers of
  /// [other], which must follow the same table.
  ///
  /// The engine calls back the dispatch it started with, so a hot reload
  /// that keeps the engine hands it the handlers built on the new code
  /// through this one. A request in flight finishes on the handler it
  /// started with, and [inFlight] keeps counting it.
  ///
  /// ```dart
  /// running.adopt(EngineDispatch([(context) => Response(body: 'new')]));
  /// ```
  void adopt(EngineDispatch other) {
    _handlers = other._handlers;
    _fallback = other._fallback;
  }

  /// The requests this dispatch holds, from their arrival to the end of
  /// their answer.
  int get inFlight => _inFlight;

  /// The count behind [inFlight].
  var _inFlight = 0;

  /// Answers [exchange] with [call] inside a zone that logs, masked, any
  /// error nothing caught.
  ///
  /// The engine calls the host outside every zone, so an error a route
  /// leaves in a future nobody awaits would otherwise be an uncaught error
  /// of the root zone, which ends the process; [serve] runs shelf_io in
  /// the same kind of zone. The zone is forked once, so a request costs
  /// one `run`. The answer is handed back to the engine, which answers 500
  /// a request whose answer fails before it was written.
  Future<void> guarded(engine.EngineRequest exchange) =>
      _zone.run(() => call(exchange));

  /// The zone [guarded] runs every request in.
  static final _zone = Zone.root.fork(
    specification: ZoneSpecification(
      handleUncaughtError: (self, parent, zone, error, stackTrace) =>
          _escaped(error, stackTrace),
    ),
  );

  /// Answers [exchange] with the handler of its route.
  ///
  /// A handler that throws answers 500, the failure logged and masked
  /// ([failedRequest]), as under shelf_io.
  Future<void> call(engine.EngineRequest exchange) async {
    _inFlight++;
    try {
      final route = exchange.head.route;
      final handler = route == _fallbackRoute
          ? _fallback
          : route < _handlers.length
          ? _handlers[route]
          : null;
      final request = Request._(_EngineSource(exchange));
      if (handler == null) {
        await _answerOnEngine(exchange, Router.routeNotFound);
      } else if (await _answer(handler, request, exchange)
          case final response?) {
        await _answerOnEngine(exchange, response);
      }
    } finally {
      _inFlight--;
    }
  }

  /// The response of [handler] to [request], the request [exchange]
  /// carries, the 500 of [failedRequest] when it throws, or null when the
  /// request answered itself.
  ///
  /// A [shelf.HijackException] says the request answered itself, a socket
  /// accepted, and nothing more is to be sent. One thrown by a handler that
  /// answered nothing is answered 500 through [failedRequest], as [serve]
  /// does.
  static Future<Response?> _answer(
    Handler handler,
    Request request,
    engine.EngineRequest exchange,
  ) async {
    try {
      return await handler(
        RequestContext._sharing(request, const _ContextState()),
      );
    } on shelf.HijackException catch (error, stackTrace) {
      if (exchange.answered) return null;
      return failedRequest(request, error, stackTrace);
    } on Object catch (error, stackTrace) {
      return failedRequest(request, error, stackTrace);
    }
  }
}

/// A server of the engine, or the worker of an isolate attached to it, as
/// a [HttpServer], so that what starts and stops a server of shelf_io
/// starts and stops it the same way.
///
/// [port] and [address] are those the engine listens on; [close] shuts
/// the engine down, letting the requests in flight finish within
/// [shutdownGrace] unless `force` is set, and, on a worker, lets go of the
/// worker; [connectionsInfo] counts the requests this isolate holds as
/// active ([EngineDispatch.inFlight]), which is what `shutDown` waits on.
/// It yields no [HttpRequest]: the engine hands requests to the dispatch,
/// never to a listener of this stream. The members that tune dart:io,
/// such as [idleTimeout], throw an [UnsupportedError], since the engine
/// takes those bounds from its settings.
///
/// ```dart
/// final server = await serve(handler, InternetAddress.loopbackIPv4, 0);
/// server.port; // the port the engine listens on
/// await server.close(force: true);
/// ```
@internal
final class EngineHttpServer extends Stream<HttpRequest> implements HttpServer {
  /// The server that started [_server] on [address], answering with
  /// [_dispatch], from the settings and the routes [_table] describes.
  EngineHttpServer.started(
    engine.EngineServer server,
    this.address,
    this._dispatch, {
    required String table,
  }) : _server = server,
       _table = table,
       _worker = null,
       port = server.port;

  /// The worker of this isolate, attached to a server another isolate
  /// started on [address], answering with [_dispatch].
  EngineHttpServer.attached(
    engine.EngineWorker worker,
    this.address,
    this._dispatch, {
    required this.port,
  }) : _worker = worker,
       _server = null,
       _table = null;

  /// The time [close] leaves the requests in flight, eight seconds, the
  /// grace of `shutDown`.
  static const shutdownGrace = Duration(seconds: 8);

  /// The server this isolate started, or null on a worker.
  final engine.EngineServer? _server;

  /// The worker of this isolate when another started the server.
  final engine.EngineWorker? _worker;

  /// The dispatch the requests of this isolate go to.
  final EngineDispatch _dispatch;

  /// The settings and the routes [_server] started from, as
  /// [_tableOf] writes them, or null on a worker.
  final String? _table;

  @override
  final InternetAddress address;

  @override
  final int port;

  /// The address of the native server, which another isolate attaches its
  /// worker to.
  ///
  /// Throws a [StateError] on a worker, or once the server is shut down.
  int get engineAddress => _server!.address;

  /// Answers the requests that arrive from now on with [dispatch] when
  /// this server started on [settings] and [routes], and returns whether
  /// it did.
  ///
  /// The engine builds its table once, before it listens, so a hot reload
  /// whose routes, bounds or settings changed needs another engine: this
  /// returns false and changes nothing, and the caller closes this server
  /// and starts one on the new table. A reload that changed only the code
  /// of the handlers keeps the engine, its connections and its counters.
  /// Always false on a worker, which started nothing.
  ///
  /// ```dart
  /// if (!running.swapHandlers(settings: settings, routes: routes, dispatch: dispatch)) {
  ///   await running.close(force: true);
  /// }
  /// ```
  bool swapHandlers({
    required engine.EngineSettings settings,
    required List<engine.EngineRoute> routes,
    required EngineDispatch dispatch,
  }) {
    if (_table == null || _table != _tableOf(settings, routes)) return false;
    _dispatch.adopt(dispatch);
    return true;
  }

  /// The metrics of the engine, in the text format of Prometheus.
  ///
  /// Throws a [StateError] on a worker, or once the server is shut down.
  String metrics() => _server!.metrics();

  @override
  Future<void> close({bool force = false}) async {
    if (_server case final server?) {
      await server.shutdown(grace: force ? Duration.zero : shutdownGrace);
    } else if (force) {
      _worker!.close();
    }
  }

  @override
  HttpConnectionsInfo connectionsInfo() =>
      HttpConnectionsInfo()..active = _dispatch.inFlight;

  @override
  StreamSubscription<HttpRequest> listen(
    void Function(HttpRequest event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => const Stream<HttpRequest>.empty().listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  bool get autoCompress => false;

  @override
  set autoCompress(bool value) => throw _tuning('autoCompress');

  @override
  HttpHeaders get defaultResponseHeaders => throw _tuning('defaultHeaders');

  @override
  Duration? get idleTimeout => throw _tuning('idleTimeout');

  @override
  set idleTimeout(Duration? value) => throw _tuning('idleTimeout');

  @override
  String? get serverHeader => null;

  @override
  set serverHeader(String? value) => throw _tuning('serverHeader');

  @override
  set sessionTimeout(int value) => throw _tuning('sessionTimeout');

  /// The error of a member of dart:io named [member] that the engine does
  /// not have.
  static UnsupportedError _tuning(String member) => UnsupportedError(
    'the engine takes $member from its settings, not from its HttpServer',
  );
}

/// [serve] on the engine: a server of one isolate whose every request goes
/// to [handler], through a table without routes and `fallback`.
///
/// The engine answers what scribe answered in front of the handler: a
/// request past [maxConcurrentRequests] receives 503, a method outside
/// [HttpMethod] 405 and a bad `Host` 400, each with a JSON body; it adds
/// `X-XSS-Protection: 0` and the other defaults, `X-Powered-By` only with
/// [poweredByHeader], and bounds every connection as `serve` does. TLS
/// comes to the engine as files, so a [SecurityContext] cannot be handed
/// over: throws an [ArgumentError] when [securityContext] is given, and,
/// as [serve] does, when [maxConcurrentRequests] is under one. The
/// engine reads the client address and the scheme behind the proxies
/// `TRUSTED_PROXY_HOPS` counts in the open [Environment], the number
/// `requestScope()` reads.
Future<HttpServer> _serveOnEngine(
  Handler handler,
  Object address,
  int port, {
  required String? poweredByHeader,
  required SecurityContext? securityContext,
  required bool shared,
  required int? maxConcurrentRequests,
}) async {
  if (securityContext != null) {
    throw ArgumentError.value(
      securityContext,
      'securityContext',
      'the engine reads its certificate from files; serve without '
          '$engineSwitch=1 to use a SecurityContext',
    );
  }
  if (maxConcurrentRequests case final max? when max < 1) {
    throw ArgumentError.value(
      max,
      'maxConcurrentRequests',
      'must be 1 or more',
    );
  }
  final bound = address is InternetAddress
      ? address
      : (await InternetAddress.lookup('$address')).first;
  return startEngine(
    settings: engine.EngineSettings(
      address: bound.address,
      port: port,
      reusePort: shared,
      maxConcurrentRequests: maxConcurrentRequests ?? _engineMaxRequests,
      trustedProxyHops: Environment.lookup<int>('TRUSTED_PROXY_HOPS'),
      poweredBy: poweredByHeader,
      fallback: true,
      accessLog: false,
      metricsPrefix: 'scribe',
    ),
    dispatch: EngineDispatch(const [], fallback: handler),
    address: bound,
  );
}

/// Starts the engine on [settings] with the [routes] of its table, every
/// request going to [dispatch], whose handlers follow the same order, and
/// returns it as an [HttpServer] that listens on [address].
///
/// The lines the engine asks to write go to the log of scribe
/// ([logEngineRecord]), and an error that escapes a request goes to it
/// masked, as under [serve]. Throws an [engine.EngineStartError] with the
/// reason of the engine when it refuses [settings] or [routes].
///
/// ```dart
/// final server = startEngine(
///   settings: const EngineSettings(port: 8080),
///   routes: [EngineRoute(['GET'], '/')],
///   dispatch: EngineDispatch([(context) => Response(body: 'hi')]),
///   address: InternetAddress.anyIPv4,
/// );
/// ```
@internal
EngineHttpServer startEngine({
  required engine.EngineSettings settings,
  required EngineDispatch dispatch,
  required InternetAddress address,
  List<engine.EngineRoute> routes = const [],
}) {
  final server = engine.EngineServer.start(
    settings: settings,
    routes: routes,
    onRequest: dispatch.guarded,
    onLog: logEngineRecord,
    onError: _escaped,
  );
  return EngineHttpServer.started(
    server,
    address,
    dispatch,
    table: _tableOf(settings, routes),
  );
}

/// [settings] and [routes] as one text, the JSON the engine reads them
/// in, so that two tables compare by what the engine would see.
String _tableOf(
  engine.EngineSettings settings,
  List<engine.EngineRoute> routes,
) => jsonEncode({
  'server': settings.toJson(),
  'routes': [for (final route in routes) route.toJson()],
});

/// Attaches this isolate to the engine another isolate started, whose
/// native address is [engineAddress], as a worker answering with
/// [dispatch], and returns it as an [HttpServer] on [address] and [port].
///
/// [dispatch] must hold the handlers of the same table, in the same
/// order, as the dispatch of the isolate that started the engine, since
/// a request names its route by its place in that table.
///
/// ```dart
/// final worker = attachEngine(
///   address,
///   address: InternetAddress.anyIPv6,
///   port: 8080,
///   dispatch: dispatch,
/// );
/// ```
@internal
EngineHttpServer attachEngine(
  int engineAddress, {
  required InternetAddress address,
  required int port,
  required EngineDispatch dispatch,
}) {
  final worker = engine.EngineWorker.attach(
    engineAddress,
    dispatch.guarded,
    onError: _escaped,
  );
  return EngineHttpServer.attached(worker, address, dispatch, port: port);
}

/// The cap the engine takes when [serve] is told to lift its own, the
/// highest the engine accepts: it always has one.
const _engineMaxRequests = 65536;

/// Writes [record], a line the engine asks the host to write, in the log
/// of scribe, under the scope the engine names, `http` by default.
///
/// The engine hands the query of a request apart from its path, as the
/// client sent it, so that the host masks it: its `query` field goes
/// through [Redaction.redactText], as `requestLogger` writes it.
///
/// ```dart
/// logEngineRecord(record); // {"scope":"http","message":"...",...}
/// ```
@internal
void logEngineRecord(engine.LogRecord record) {
  final fields = <String, Object?>{
    for (final MapEntry(:key, :value) in record.fields.entries)
      key: key == 'query' && value is String
          ? Redaction.redactText(value)
          : value,
  };
  Logger(record.logger.isEmpty ? 'http' : record.logger).log(
    switch (record.level) {
      engine.LogLevel.debug => LogLevel.debug,
      engine.LogLevel.info => LogLevel.info,
      engine.LogLevel.warning => LogLevel.warning,
      engine.LogLevel.error => LogLevel.error,
    },
    record.message,
    fields: fields,
  );
}

/// The routes of the engine for [route], one per method its [Endpoints]
/// answers, each with the bounds of the class of that method.
///
/// A class's [Endpoint.maxBodyBytes] and [Endpoint.bodyTimeout] bound the
/// body in the engine before scribe reads it, and its [Endpoint.deadline],
/// or [defaultRequestDeadline] raised to its [Endpoint.bodyTimeout] when
/// it sets none, is the time the engine waits for the answer, the rule of
/// `requestDeadline()`. The engine answers `HEAD` through the `GET` of a
/// route that has no class for it, and 405 with `Allow` to a method no
/// class answers. A [Subscription] opens sockets with its own bounds,
/// [Subscription.allowedOrigins], [Subscription.heartbeat] and
/// [Subscription.maxMessageBytes], which the engine checks before the
/// request reaches scribe: a page of an origin it refuses gets 403, and a
/// request that is not an opening 404, without running `send`. Any other
/// route may still open a socket, through `webSocketHandler`, which checks
/// the origin itself.
///
/// ```dart
/// engineRoutesOf(ScribeRoute('/todos/<id>', Endpoints([TodoGet()])));
/// // [EngineRoute(['GET'], '/todos/<id>', ...)]
/// ```
@internal
List<engine.EngineRoute> engineRoutesOf(ScribeRoute route) => [
  for (final endpoint in route.endpoints._byMethod.values)
    engine.EngineRoute(
      [endpoint.method.value],
      route.pattern,
      socket: switch (endpoint) {
        final Subscription subscription => engine.EngineSocketOptions(
          allowedOrigins: subscription.allowedOrigins,
          protocols: const [subscriptionProtocol],
          pingInterval: subscription.heartbeat,
          maxMessageBytes: subscription.maxMessageBytes,
        ),
        _ => null,
      },
      maxBodyBytes: endpoint.maxBodyBytes,
      bodyTimeout: endpoint.bodyTimeout,
      deadline:
          endpoint.deadline ??
          (endpoint.bodyTimeout > defaultRequestDeadline
              ? endpoint.bodyTimeout
              : defaultRequestDeadline),
    ),
];

/// The handler of [route] for a request the engine routed to it: the
/// route's middleware and [Endpoints], with the parameters the engine
/// read, the request moved below the route's folder as [RouteTable] moves
/// it.
///
/// A request that did not come from the engine is matched in Dart, as by
/// [RouteTable].
@internal
Handler engineRouteHandler(ScribeRoute route) => (context) {
  final request = context.request;
  if (request._source case _EngineSource(:final exchange)) {
    final params = exchange.head.params;
    return route._answer(context, [
      for (final name in route._pattern.names) params[name] ?? '',
    ], request._routingPath);
  }
  return RouteTable([route]).call(context);
};

/// The handlers of a server of [routes] on the engine and the routes of
/// its table, in the same order: [reserved] first, each with its
/// handler, then each route of [routes] with [wrap] around its handler.
///
/// ```dart
/// final (table, handlers) = engineTableOf(
///   buildRoutes(),
///   wrap: (handler) => scope.addHandler(handler),
/// );
/// ```
@internal
(List<engine.EngineRoute>, List<Handler>) engineTableOf(
  List<ScribeRoute> routes, {
  required Handler Function(Handler handler) wrap,
  List<(engine.EngineRoute, Handler)> reserved = const [],
}) {
  final table = <engine.EngineRoute>[];
  final handlers = <Handler>[];
  for (final (route, handler) in reserved) {
    table.add(route);
    handlers.add(handler);
  }
  for (final route in routes) {
    final handler = wrap(engineRouteHandler(route));
    for (final engineRoute in engineRoutesOf(route)) {
      table.add(engineRoute);
      handlers.add(handler);
    }
  }
  return (table, handlers);
}
