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

/// The request a handler answers, the values middleware provided for it,
/// and, for a route, its [body] decoded as a [T].
///
/// A handler receives one context per request. A middleware that opens a
/// connection or authenticates a user hands the result down with [provide],
/// and the handler takes it back with [read], so neither needs a global
/// that every request would share. Each [provide] returns a new context and
/// leaves this one as it was, so a value provided by an inner middleware
/// never reaches an outer one.
///
/// The `call` of a [Get], [Post] or another method base receives a
/// `RequestContext<T>`, whose [body] scribe has decoded as the [T] of the
/// route before `call` runs; a middleware or a handler writes
/// `RequestContext` without a type, reads the request from [request], and
/// has no decoded body. A test that calls a route directly takes a double
/// from `TestRequestContext`, which is why this class stays open to
/// `implements`.
///
/// ```dart
/// Handler middleware(Handler handler) {
///   return handler.use(provider<String>((context) => 'Welcome'));
/// }
///
/// class UserAdd extends Post<User> {
///   @override
///   Future<Result> call(RequestContext<User> context) async {
///     final greeting = context.read<String>(); // Welcome
///     return Ok(context.body, status: 201);
///   }
/// }
/// ```
class RequestContext<T extends Object?> {
  /// A context for [request] itself with [_state], whose parameters are
  /// the ones [request] already carries.
  RequestContext._sharing(this.request, this._state);

  /// The request this context answers.
  final Request request;

  /// The parameters and provided values this context carries.
  final _ContextState _state;

  /// The body of the request, decoded as the [T] of the route: null for a
  /// route of `void`, and for an empty body when [T] is nullable.
  ///
  /// Throws a [StateError] in a middleware or a handler, whose context no
  /// route decoded: they read the raw body with [Request.body].
  T get body => throw StateError(
    'context.body is the body a route decoded; a middleware or a handler '
    'reads context.request.body().',
  );

  /// A copy of this context in which [read] of [V] returns what [create]
  /// returns.
  ///
  /// [create] runs at each [read], never here, so a value no handler reads
  /// costs nothing; a value meant to be shared is built once outside and
  /// returned by [create]. Values are keyed by the type [V] itself, so
  /// providing the same type again hides the earlier value from everything
  /// below, and two types of the same name from two libraries never mix.
  /// The copy of the context a route received keeps its decoded [body].
  /// Nothing is copied: the new context points at this one and shares its
  /// [request], so a body one of them read, and the bound an endpoint set
  /// on it, hold for both.
  ///
  /// ```dart
  /// final inner = context.provide<int>(() => 42);
  /// inner.read<int>(); // 42
  /// ```
  RequestContext<T> provide<V extends Object?>(V Function() create) {
    return RequestContext<T>._sharing(request, _state.provide<V>(create));
  }

  /// The value of type [R] a middleware above this handler provided.
  ///
  /// Throws a [StateError] that shows how to provide [R] when nothing did:
  /// a missing value is a wiring mistake, never a state a request can
  /// recover from.
  ///
  /// ```dart
  /// final user = context.read<User>();
  /// ```
  R read<R>() {
    final create = _state.lookup<R>();
    if (create == null) {
      throw StateError('''
context.read<$R>() called with a request context that does not contain a $R.

This can happen if $R was not provided to the request context:
  ```dart
  // _middleware.dart
  Handler middleware(Handler handler) {
    return handler.use(provider<$R>((context) => $R()));
  }
  ```
''');
    }
    return (create as R Function())();
  }

  /// Who is making this request: the caller the route's `caller` check or
  /// an authentication middleware recorded in the [RequestScope], or
  /// [Caller.anonymous] when none did, or outside a scope.
  Caller get caller => RequestScope.current?.caller ?? Caller.anonymous;

  /// The account behind this request, or null when [caller] is not one.
  ///
  /// ```dart
  /// final owner = context.account?.id;
  /// ```
  AuthenticatedCaller? get account => caller.account;

  /// The identifier of this request, also sent back in the `x-request-id`
  /// header and written on every log line of the request.
  ///
  /// Throws a [StateError] outside the scope `requestScope()` opens, which
  /// the generated server puts around every request.
  String get requestId =>
      RequestScope.current?.requestId ??
      (throw StateError(
        'context.requestId needs the scope of requestScope(), which the '
        'generated server opens around every request.',
      ));

  /// The address the request came from, or null outside a scope.
  ///
  /// Behind proxies, it is the address the `TRUSTED_PROXY_HOPS` last of
  /// them wrote in `X-Forwarded-For`; without that variable, the address
  /// of the connection, which is the proxy's own.
  String? get ip => RequestScope.current?.ip;

  /// The method of this request.
  HttpMethod get method => request.method;

  /// The path of this request, percent-encoded as it was sent, without its
  /// query string, such as `/todos/7`.
  String get path => request.uri.path;

  /// The value of the header [name], whose case does not matter, its
  /// repeated values joined by commas, or null when the request has none.
  ///
  /// ```dart
  /// context.header('X-Api-Key'); // the same as 'x-api-key'
  /// ```
  String? header(String name) => request.headers[name];

  /// Every header of this request; a lookup ignores the case of a name.
  Map<String, String> get headers => request.headers;

  /// The value of the query parameter [name], decoded, or null when the
  /// query has none.
  ///
  /// Throws a [Refusal.invalid], a 400, when the query does not decode as
  /// UTF-8, such as `?sort=%ff` ([_queryOf]).
  ///
  /// ```dart
  /// // GET /todos?sort=title
  /// context.query('sort'); // title
  /// ```
  String? query(String name) => _queryOf(request)[name];

  /// The proof that this request comes from an account of [role], which
  /// reads and writes past the owner filter of a table.
  ///
  /// Throws a [Refusal.denied], answered `403`, for any other caller.
  ///
  /// ```dart
  /// final admin = context.requireRole('admin');
  /// ```
  System requireRole(String role) => caller.requireRole(role);

  /// The proof that this request comes from another service, which proved
  /// the internal secret.
  ///
  /// Throws a [Refusal.denied], answered `403`, for any other caller.
  System requireService() => caller.requireService();

  /// The value of the path parameter [name], as the client sent it, still
  /// percent-encoded: one of the route that matched, such as `id` in
  /// `[id].dart`, or of a folder above it, such as `user` in
  /// `[user]/posts.dart`.
  ///
  /// A parameter is one segment of the path, and the value keeps it so: a
  /// `%2F` stays `%2F` rather than becoming a slash, and `..%2F` or `%00`
  /// cannot turn into a path or a NUL in a route that builds a file name
  /// or a storage key from it. A route that needs the text, a name with a
  /// space or an accent, decodes it with `Uri.decodeComponent` and checks what it gets.
  ///
  /// The name of a route file says which parameters exist, so asking for
  /// another one is a mistake in the route: it throws a [StateError] that
  /// names it rather than answering null.
  ///
  /// ```dart
  /// // routes/users/[user]/posts/[id].dart, for /users/ana%20b/posts/7
  /// context.param('user'); // ana%20b
  /// Uri.decodeComponent(context.param('user')); // ana b
  /// context.param('id'); // 7
  /// ```
  String param(String name) {
    final value = _state.params[name] ?? _state.mountedParams[name];
    if (value == null) {
      throw StateError(
        "context.param('$name') called for a route that has no parameter "
        '$name.',
      );
    }
    return value;
  }

  /// The path parameters every [Router.mount] above this handler captured,
  /// by name, empty when no mount captured any.
  ///
  /// A route inside a mounted router sees only the parameters of its own
  /// path in [Request.params]; the ones of the mount prefix, such as
  /// `user` in `/users/<user>`, are here. The map cannot be modified.
  Map<String, String> get mountedParams {
    final params = _state.mountedParams;
    return params.isEmpty ? _emptyParams : UnmodifiableMapView(params);
  }
}

/// The query parameters of [request], decoded.
///
/// The query is the client's own text, and `%ff` in it is no character
/// once decoded: [Uri.queryParameters] then throws a [FormatException],
/// which would answer 500 and write an error to the log for what is a
/// mistake of the client. It answers 400 instead.
///
/// Throws a [Refusal.invalid] when the query does not decode as UTF-8.
///
/// ```dart
/// // GET /todos?sort=%ff
/// _queryOf(request); // throws a 400
/// ```
Map<String, String> _queryOf(Request request) {
  try {
    return request.uri.queryParameters;
  } on FormatException {
    throw const Refusal.invalid('The query is not UTF-8 once decoded.');
  }
}
