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

/// One route of a project: the path a file of `routes/` answers, the
/// classes of that file, and the middleware of the folders above it.
///
/// The server of a project serves a flat list of these, which `scribe dev`
/// and `scribe build` write from `routes/` (`buildRoutes()` in the
/// generated `routes.dart`): one route per file, two for the `index.dart`
/// of a folder, which answers its path with and without the slash at its
/// end. The list has the shape the engine routes by, a pattern per route
/// and nothing nested, so the same list can be handed to it; until scribe
/// serves through the engine, [RouteTable] matches it in Dart, by the same
/// rules.
///
/// [pattern] is the whole path, its parameters written `<name>` as the
/// engine reads them ([_PathPattern]). [folder] is the part of it the
/// folder of the file answers, `/` for `routes/` itself: a route reads
/// [Request.url] after it and the parameters of the folder in
/// [RequestContext.mountedParams], its own in [Request.params], as it did
/// when each folder was a mounted router. [middleware] wraps the route,
/// the outermost first: those of `routes/_middleware.dart` and of every
/// folder down to the file's own. They run once per request, and only for
/// the route that answers it, so a path no route serves never reaches
/// them.
///
/// ```dart
/// final user = Endpoints([UserGet()]);
/// ScribeRoute(
///   '/users/<id>/posts',
///   Endpoints([PostsGet()]),
///   folder: '/users/<id>',
///   middleware: [users.middleware],
/// );
/// // GET /users/ada/posts: context.param('id') is ada, request.url is posts
/// ```
final class ScribeRoute {
  /// The route of [endpoints] on [pattern], below [folder] and wrapped in
  /// [middleware], the outermost first.
  ///
  /// Throws an [ArgumentError] when [pattern] is not one the engine
  /// accepts, or when [folder] is not the start of [pattern], segment for
  /// segment.
  ScribeRoute(
    this.pattern,
    this.endpoints, {
    this.folder = '/',
    this.middleware = const [],
  }) : _pattern = _PathPattern(pattern),
       _folderNames = _PathPattern(folder).names.toSet(),
       _folderSegments = folder == '/' ? 0 : '/'.allMatches(folder).length {
    if (folder != '/' &&
        !(pattern == folder || pattern.startsWith('$folder/'))) {
      throw ArgumentError.value(
        folder,
        'folder',
        'must be the start of the pattern $pattern',
      );
    }
  }

  /// The path this route answers, its parameters written `<name>`, such as
  /// `/users/<id>/posts`.
  final String pattern;

  /// The part of [pattern] the folder of the route answers, `/` for
  /// `routes/` itself, such as `/users/<id>`.
  final String folder;

  /// The middleware that wraps [endpoints], the outermost first.
  final List<Middleware> middleware;

  /// The classes of the route file, one per method.
  final Endpoints endpoints;

  /// [pattern], compiled.
  final _PathPattern _pattern;

  /// The number of segments of [folder], zero for `/`.
  final int _folderSegments;

  /// The names of the parameters [folder] declares.
  final Set<String> _folderNames;

  /// [endpoints] inside [middleware], composed once when the table is
  /// built.
  late final Handler _handler = middleware.reversed.fold<Handler>(
    endpoints.call,
    (inner, wrap) => wrap(inner),
  );

  /// The response of this route to [context], whose path [routingPath]
  /// gave the parameters [values], in the order of the pattern's names:
  /// [RouteTable] matches them in Dart, the engine hands them over.
  ///
  /// The request is moved below [folder], as a mounted router moved it,
  /// so that [Request.url] starts after the folder; the values of the
  /// folder's parameters join [RequestContext.mountedParams], and the
  /// others are [Request.params].
  Future<Response> _answer(
    RequestContext context,
    List<String> values,
    String routingPath,
  ) async {
    final names = _pattern.names;
    final own = <String, String>{};
    final mounted = <String, String>{};
    for (var index = 0; index < names.length; index++) {
      final name = names[index];
      (_folderNames.contains(name) ? mounted : own)[name] = values[index];
    }
    final request = context.request;
    final moved = _folderSegments == 0
        ? request._routedWith(own)
        : request._mountedAt(
            request.uri.path.length -
                routingPath.length +
                RouteTable._folderLength(routingPath, _folderSegments),
            own,
          );
    final state = mounted.isEmpty
        ? context._state.withParams(own)
        : context._state.mountedWith(own, mounted);
    MatchedRoute._current?._matched(pattern);
    return _handler(RequestContext._sharing(moved, state));
  }
}

/// The handler of a project's routes: the first [ScribeRoute] whose pattern
/// matches the path of a request, tried as the engine tries them.
///
/// A route without parameters is found by its path at once, before any
/// other; the routes with parameters are then tried in the order of the
/// list, so the list puts the more specific first, as `scribe` writes it.
/// A request no route matches gets [Router.routeNotFound], which lets an
/// enclosing router try its next route, and one whose method scribe does
/// not know gets [Router.methodNotAllowed]. The route that answers writes
/// its pattern in the [MatchedRoute] of the request, which the metrics
/// read.
///
/// ```dart
/// final routes = RouteTable([
///   ScribeRoute('/', Endpoints([Home()])),
///   ScribeRoute('/users/<id>', Endpoints([UserGet()]), folder: '/users'),
/// ]);
/// await serve(routes.call, InternetAddress.anyIPv4, 8080);
/// ```
final class RouteTable {
  /// The table of [routes], in the order they are tried.
  ///
  /// Throws an [ArgumentError] when two routes have the same pattern, which
  /// the engine refuses too: the second could never answer.
  RouteTable(Iterable<ScribeRoute> routes) {
    for (final route in routes) {
      if (!_patterns.add(route.pattern)) {
        throw ArgumentError.value(
          route.pattern,
          'routes',
          'two routes have this pattern',
        );
      }
      if (route._pattern.isLiteral) {
        _literal[route.pattern] = route;
      } else {
        _dynamic.add(route);
      }
    }
  }

  /// The patterns of the routes, to refuse one given twice.
  final _patterns = <String>{};

  /// The routes without parameters, by their path.
  final _literal = <String, ScribeRoute>{};

  /// The routes with parameters, in the order they are tried.
  final _dynamic = <ScribeRoute>[];

  /// The response of the route that matches the request of [context].
  Future<Response> call(RequestContext context) async {
    final request = context.request;
    if (request._supportedMethod == null) {
      return _patterns.isEmpty ? Router.routeNotFound : Router.methodNotAllowed;
    }
    final path = request._routingPath;
    if (_literal[path] case final route?) {
      return route._answer(context, const [], path);
    }
    for (final route in _dynamic) {
      if (route._pattern.match(path) case final values?) {
        return route._answer(context, values, path);
      }
    }
    return Router.routeNotFound;
  }

  /// The length of the first [segments] segments of [path], its leading
  /// slash included: the part of the path a folder of that many segments
  /// answers, since each parameter of a folder takes one segment.
  static int _folderLength(String path, int segments) {
    var end = 0;
    for (var segment = 0; segment < segments; segment++) {
      final next = path.indexOf('/', end + 1);
      if (next == -1) return path.length;
      end = next;
    }
    return end;
  }
}
