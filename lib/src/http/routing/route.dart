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

/// One route of a [Router]: the method it answers, its pattern, and how it
/// answers a request that matches.
///
/// Each kind answers its own way: an endpoint calls the handler of the
/// route, a HEAD route answers with the headers of the GET route and no
/// body, a mount hands the request to another handler with the matched
/// prefix moved out of its URL. The router only matches and calls
/// [invoke], whatever the kind.
sealed class _Route {
  /// The route answering [_method], every method when null, on [pattern],
  /// with the handler [_call].
  _Route(this._method, this.pattern, this._call);

  /// The method this route answers, or null when it answers every method.
  final HttpMethod? _method;

  /// The pattern a request path must match.
  final _RoutePattern pattern;

  /// The handler of this route, adapted once to its parameters.
  final _RouteCall _call;

  /// Whether this route answers a request sent with [method].
  bool answers(HttpMethod method) => _method == null || _method == method;

  /// The response of this route to [context], with [params], the values
  /// [pattern] matched, readable in [Request.params] by the handler.
  Future<Response> invoke(RequestContext context, Map<String, String> params);
}

/// A route that calls its handler: a [Handler], or a function taking the
/// context then one string per parameter of the pattern.
final class _EndpointRoute extends _Route {
  /// The route answering [method], every method when null, on [pattern]
  /// with [handler].
  _EndpointRoute(HttpMethod? method, _RoutePattern pattern, Function handler)
    : super(method, pattern, _routeCallOf(handler, pattern.names));

  /// Calls the handler with the parameters of the route in the context,
  /// and after it for a handler that takes them.
  @override
  Future<Response> invoke(
    RequestContext routed,
    Map<String, String> params,
  ) async {
    final context = RequestContext._sharing(
      routed.request._routedWith(params),
      routed._state.withParams(params),
    );
    MatchedRoute._current?._matched(pattern.source);
    return _call(context, params);
  }
}

/// The HEAD route a GET route brings along: the response of the GET
/// handler, with its headers and no body ([_headOf]).
final class _HeadRoute extends _EndpointRoute {
  /// The HEAD route of the GET route answering [pattern] with [handler].
  _HeadRoute(_RoutePattern pattern, Function handler)
    : super(HttpMethod.head, pattern, handler);

  @override
  Future<Response> invoke(
    RequestContext context,
    Map<String, String> params,
  ) async {
    return _headOf(await super.invoke(context, params));
  }
}

/// A route that hands every request under a prefix to another handler,
/// added by [Router.mount].
///
/// The handler sees the request with the prefix moved out of its URL,
/// receives the parameters of the prefix after the context, and finds
/// them, with those of every enclosing mount, in
/// [RequestContext.mountedParams]. The rest of the path, which the
/// pattern of a mount below its prefix captures, is none of them.
final class _MountRoute extends _Route {
  /// The mount of [handler] on [prefix] itself, without a trailing slash.
  factory _MountRoute.exact(String prefix, Function handler) =>
      _MountRoute._(prefix, _RoutePattern(prefix), handler);

  /// The mount of [handler] on every path below [prefix], the rest of the
  /// path captured in the parameter [_restParam].
  factory _MountRoute.below(String prefix, Function handler) => _MountRoute._(
    prefix,
    _RoutePattern(
      '${prefix.endsWith('/') ? prefix : '$prefix/'}<$_restParam|[^]*>',
    ),
    handler,
  );

  /// The mount of [handler] on [pattern], written [_prefix], answering
  /// every method.
  _MountRoute._(this._prefix, _RoutePattern pattern, Function handler)
    : super(
        null,
        pattern,
        _routeCallOf(handler, [
          for (final name in pattern.names)
            if (name != _restParam) name,
        ]),
      );

  /// The name of the parameter that captures the rest of the path.
  static const _restParam = '__path';

  /// The prefix this mount was added with, which the routes below it
  /// carry in their [MatchedRoute.pattern].
  final String _prefix;

  /// Hands the request to the mounted handler, with the prefix moved out of
  /// its URL and the parameters of the prefix added to
  /// [RequestContext.mountedParams].
  ///
  /// The rest of the path the pattern captured ends the requested path, so
  /// the prefix is everything before it; the request only notes it
  /// ([Request._mountedAt]), and no shelf request is built. The prefix
  /// joins the [MatchedRoute] of the request while the handler runs.
  @override
  Future<Response> invoke(
    RequestContext context,
    Map<String, String> params,
  ) async {
    final request = context.request;
    final rest = params[_restParam] ?? '';
    final state = context._state.mountedWith(params, {
      for (final MapEntry(:key, :value) in params.entries)
        if (key != _restParam) key: value,
    });
    final mounted = RequestContext._sharing(
      request._mountedAt(
        request._request.requestedUri.path.length - rest.length,
        state.params,
      ),
      state,
    );
    final record = MatchedRoute._current;
    if (record == null) return _call(mounted, params);
    return record._inside(_prefix, () => _call(mounted, params));
  }
}

/// The handler of a route, adapted to the shape it was written in: it
/// takes the context and the values the pattern of its route matched.
typedef _RouteCall =
    FutureOr<Response> Function(
      RequestContext context,
      Map<String, String> params,
    );

/// [handler] as a [_RouteCall] that passes it the parameters [names], in
/// order, adapted once when its route is added so a request only calls it.
///
/// A [Handler] receives the context alone and reads the parameters from
/// it. The shapes the generated server and most routers use, a typed
/// function of the context and up to four strings, are called directly:
/// calling through [Function.apply] goes through reflection, which costs a
/// measurable share of a request in a compiled server. Any other shape,
/// such as an untyped closure, still goes through [Function.apply].
///
/// ```dart
/// final call = _routeCallOf(
///   (RequestContext context, String id) => Response(body: id),
///   ['id'],
/// );
/// await call(context, {'id': '7'}); // a response whose body is 7
/// ```
_RouteCall _routeCallOf(Function handler, List<String> names) =>
    switch ((handler, names)) {
      (final Handler route, _) => (context, params) => route(context),
      (
        final FutureOr<Response> Function(RequestContext, String) route,
        [final a],
      ) =>
        (context, params) => route(context, params[a]!),
      (
        final FutureOr<Response> Function(RequestContext, String, String) route,
        [final a, final b],
      ) =>
        (context, params) => route(context, params[a]!, params[b]!),
      (
        final FutureOr<Response> Function(
          RequestContext,
          String,
          String,
          String,
        )
        route,
        [final a, final b, final c],
      ) =>
        (context, params) => route(context, params[a]!, params[b]!, params[c]!),
      (
        final FutureOr<Response> Function(
          RequestContext,
          String,
          String,
          String,
          String,
        )
        route,
        [final a, final b, final c, final d],
      ) =>
        (context, params) =>
            route(context, params[a]!, params[b]!, params[c]!, params[d]!),
      _ =>
        (context, params) =>
            Function.apply(handler, [
                  context,
                  for (final name in names) params[name]!,
                ])
                as FutureOr<Response>,
    };
