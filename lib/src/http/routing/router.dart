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

/// A handler that sends each request to the first route whose method and
/// path pattern match it.
///
/// A route is a path pattern and a handler. A pattern names a parameter
/// with `<name>`, which matches one segment, or with `<name|regexp>`,
/// which matches what a non-capturing regular expression matches; the
/// handler then receives the context followed by one string per
/// parameter, in order. Routes are tried in the order they were added, so
/// a fixed path goes before a parameter that would also match it.
///
/// A request no route matches gets [routeNotFound], a request whose method
/// scribe does not know gets [methodNotAllowed], unless the constructor sets
/// other handlers. A router mounted inside another that answers
/// [routeNotFound] lets the outer router try its next route: the server
/// scribe generates from `routes/` is built on that.
///
/// ```dart
/// final router = Router()
///   ..get('/hello', (RequestContext context) => Response(body: 'hi'))
///   ..get('/users/<id|[0-9]+>', (RequestContext context, String id) {
///     return Response(body: 'user $id');
///   });
/// ```
class Router {
  /// A router with no route, answering what none matches with
  /// [notFoundHandler] and an unknown method with
  /// [methodNotAllowedHandler].
  Router({
    Handler notFoundHandler = _defaultNotFound,
    Handler methodNotAllowedHandler = _defaultMethodNotAllowed,
  }) : _notFoundHandler = notFoundHandler,
       _methodNotAllowedHandler = methodNotAllowedHandler;

  /// The 404 response a router answers when no route matches, the JSON
  /// the engine answers a path no route serves with,
  /// `{"error":{"kind":"missing","message":"Route not found."}}`.
  ///
  /// An enclosing router that receives it, or a copy of it made with
  /// [Response.copyWith], tries its next route instead of returning it. A
  /// middleware between the two routers can therefore add a header to
  /// every response without stopping the search; a middleware that builds
  /// a response of its own answers the request.
  static final Response routeNotFound = _FixedResponse.refusal(
    HttpStatus.notFound,
    'missing',
    'Route not found.',
    routeNotFound: true,
  );

  /// The 405 response a router answers for a method outside [HttpMethod],
  /// the JSON of the engine's own 405,
  /// `{"error":{"kind":"methodNotAllowed",...}}`.
  static final Response methodNotAllowed = _FixedResponse.refusal(
    HttpStatus.methodNotAllowed,
    'methodNotAllowed',
    'This route does not answer this method.',
  );

  /// The routes of this router, in the order they are tried.
  final List<_Route> _routes = [];

  /// The handler for a request no route matches.
  final Handler _notFoundHandler;

  /// The handler for a request whose method is outside [HttpMethod].
  final Handler _methodNotAllowedHandler;

  /// Adds a route that answers [verb] requests on [route] with [handler].
  ///
  /// [verb] is one of [HttpMethod], in any case. A GET route also answers
  /// HEAD, with the same headers and an empty body.
  ///
  /// Throws an [ArgumentError] when [verb] is not one of [HttpMethod]: a
  /// route for another method could never be reached, since such a request
  /// is answered with [methodNotAllowed]. Throws one too when [route] does
  /// not start with a slash, or captures a group inside a parameter.
  void add(String verb, String route, Function handler) {
    final method =
        HttpMethod.tryParse(verb.toUpperCase()) ??
        (throw ArgumentError.value(
          verb,
          'verb',
          'expected a valid HTTP method',
        ));
    final pattern = _RoutePattern(route);
    if (method == HttpMethod.get) _routes.add(_HeadRoute(pattern, handler));
    _routes.add(_EndpointRoute(method, pattern, handler));
  }

  /// Adds a route that answers requests of every method on [route] with
  /// [handler].
  void all(String route, Function handler) {
    _routes.add(_EndpointRoute(null, _RoutePattern(route), handler));
  }

  /// Adds [handler] for every path under [prefix], with [prefix] removed
  /// from what it sees as [Request.url].
  ///
  /// [handler] is usually another [Router]. When [prefix] declares
  /// parameters, every route below reads them with [RequestContext.param]
  /// or in [RequestContext.mountedParams], and a [handler] that is not a
  /// [Handler] also receives them after the context. Without a
  /// trailing slash, [prefix] matches itself and every path below it; with
  /// one, only the paths below it.
  ///
  /// Throws an [ArgumentError] when [prefix] does not start with a slash.
  ///
  /// ```dart
  /// final users = Router()..get('/self', (RequestContext context) {
  ///   return Response(body: context.mountedParams['user']);
  /// });
  /// final app = Router()..mount('/users/<user>', (
  ///   RequestContext context,
  ///   String user,
  /// ) => users(context));
  /// // GET /users/ada/self answers ada
  /// ```
  void mount(String prefix, Function handler) {
    if (!prefix.startsWith('/')) {
      throw ArgumentError.value(prefix, 'prefix', 'must start with a slash');
    }
    if (!prefix.endsWith('/')) _routes.add(_MountRoute.exact(prefix, handler));
    _routes.add(_MountRoute.below(prefix, handler));
  }

  /// The response of the first route matching the request of [context].
  ///
  /// A method scribe does not know answers 405, or 404 on a router without
  /// routes. The path is built once for all the routes.
  Future<Response> call(RequestContext context) async {
    final method = context.request._supportedMethod;
    if (method == null) {
      return _routes.isEmpty
          ? _notFoundHandler(context)
          : _methodNotAllowedHandler(context);
    }
    final path = context.request._routingPath;
    for (final route in _routes) {
      if (!route.answers(method)) continue;
      final params = route.pattern.match(path);
      if (params == null) continue;
      final response = await route.invoke(context, params);
      if (!response._isRouteNotFound) return response;
    }
    return _notFoundHandler(context);
  }

  /// Adds a GET route, which also answers HEAD, on [route].
  void get(String route, Function handler) {
    add(HttpMethod.get.value, route, handler);
  }

  /// Adds a HEAD route on [route].
  void head(String route, Function handler) {
    add(HttpMethod.head.value, route, handler);
  }

  /// Adds a POST route on [route].
  void post(String route, Function handler) {
    add(HttpMethod.post.value, route, handler);
  }

  /// Adds a PUT route on [route].
  void put(String route, Function handler) {
    add(HttpMethod.put.value, route, handler);
  }

  /// Adds a DELETE route on [route].
  void delete(String route, Function handler) {
    add(HttpMethod.delete.value, route, handler);
  }

  /// Adds an OPTIONS route on [route].
  void options(String route, Function handler) {
    add(HttpMethod.options.value, route, handler);
  }

  /// Adds a PATCH route on [route].
  void patch(String route, Function handler) {
    add(HttpMethod.patch.value, route, handler);
  }

  /// The handler a router uses when its constructor names none for a path
  /// no route matches.
  static Response _defaultNotFound(RequestContext context) => routeNotFound;

  /// The handler a router uses when its constructor names none for an
  /// unknown method.
  static Response _defaultMethodNotAllowed(RequestContext context) {
    return methodNotAllowed;
  }
}
