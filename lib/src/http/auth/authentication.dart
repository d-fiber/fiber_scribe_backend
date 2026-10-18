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

// ignore_for_file: deprecated_member_use_from_same_package

import 'package:scribe/src/http/auth/credentials.dart';
import 'package:scribe/src/http/messages/method.dart';
import 'package:scribe/src/http/middleware/trusted_origins.dart';
import 'package:scribe/src/http/rate_limit/unproven_quota.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/types/errors/programming_error.dart';
import 'package:scribe/src/types/errors/refusal.dart';
import 'package:scribe/src/types/scope/caller.dart';
import 'package:scribe/src/types/scope/request_scope.dart';

/// Whether a request must be authenticated, asked before reading its
/// credentials.
///
/// A middleware placed on a folder can let some requests through without
/// credentials, such as `OPTIONS` or a public `GET`, by returning false
/// for them.
typedef Applies = Future<bool> Function(RequestContext context);

/// The [Applies] of a middleware that authenticates every request.
Future<bool> _always(RequestContext context) async => true;

/// A middleware that reads Basic credentials from the `Authorization`
/// header and provides the user [authenticator] finds for them.
///
/// A request without the header, with credentials that do not decode, or
/// whose credentials [authenticator] maps to null, is answered 401 before
/// it reaches the routes. Otherwise the user is provided as a [T], which a
/// route reads with `context.read<T>()`. The password is everything after
/// the first colon, so it may hold colons itself. [applies] decides which
/// requests need credentials at all.
///
/// One of [authenticator] and [userFromCredentials] must be given;
/// [userFromCredentials] is the older form, without the context.
///
/// ```dart
/// Handler middleware(Handler handler) {
///   return handler.use(
///     basicAuthentication<User>(
///       authenticator: (context, username, password) async =>
///           context.read<Users>().check(username, password),
///     ),
///   );
/// }
/// ```
Middleware basicAuthentication<T extends Object>({
  @Deprecated('Use authenticator, which also receives the request context.')
  Future<T?> Function(String username, String password)? userFromCredentials,
  Future<T?> Function(RequestContext context, String username, String password)?
  authenticator,
  Applies applies = _always,
}) {
  assert(
    userFromCredentials != null || authenticator != null,
    'You must provide either a userFromCredentials or an authenticator '
    'function',
  );
  return _authenticate<T, BasicCredentials>(
    applies: applies,
    read: BasicCredentials.of,
    counting: _Counting.beforeCheck,
    find: (context, credentials) => authenticator != null
        ? authenticator(context, credentials.username, credentials.password)
        : userFromCredentials!(credentials.username, credentials.password),
  );
}

/// A middleware that reads a Bearer token from the `Authorization` header
/// and provides the user [authenticator] finds for it.
///
/// A request without a token, or whose token [authenticator] maps to null,
/// is answered 401. Otherwise the user is provided as a [T]. [applies]
/// decides which requests need a token at all. One of [authenticator] and
/// [userFromToken] must be given; [userFromToken] is the older form,
/// without the context.
///
/// ```dart
/// Handler middleware(Handler handler) {
///   return handler.use(
///     bearerAuthentication<User>(
///       authenticator: (context, token) async =>
///           context.read<Sessions>().userOf(token),
///     ),
///   );
/// }
/// ```
Middleware bearerAuthentication<T extends Object>({
  @Deprecated('Use authenticator, which also receives the request context.')
  Future<T?> Function(String token)? userFromToken,
  Future<T?> Function(RequestContext context, String token)? authenticator,
  Applies applies = _always,
}) {
  assert(
    userFromToken != null || authenticator != null,
    'You must provide either a userFromToken or an authenticator function',
  );
  return _authenticate<T, BearerToken>(
    applies: applies,
    read: BearerToken.of,
    find: (context, bearer) => authenticator != null
        ? authenticator(context, bearer.token)
        : userFromToken!(bearer.token),
  );
}

/// A middleware that reads the cookies of the `Cookie` header and provides
/// the user [authenticator] finds for them, refusing a request another
/// site's page sent to change something.
///
/// A browser sends the cookies of a site with every request to it,
/// whichever page asks: a form or a script on any other site can post to
/// a route and act as the user it proves, which a bearer token, that a
/// page has to set itself, never allows. So a request that may change
/// something, any method but `GET`, `HEAD` and `OPTIONS`, and a WebSocket
/// upgrade, which a page of any site may open, is answered 403 before its
/// cookies are read when a browser says it comes from another origin:
/// a `Sec-Fetch-Site` other than `same-origin` or `none`, unless its
/// `Origin` is one `CORS_ORIGINS` lists, or, from a browser too old to
/// send `Sec-Fetch-Site`, an `Origin` that is neither listed nor the host
/// the request was sent to. A request with neither header comes from a
/// program, not from a page, and carries no cookie a browser added for
/// it. The list is read once, when the middleware is built.
///
/// A cookie that proves a user should be set `HttpOnly; Secure;
/// SameSite=Lax; Path=/` under a name that starts with `__Host-`, so no
/// script reads it, no plain HTTP request carries it, no other site's
/// form posts it, and no sibling subdomain sets one of the same name.
/// `SameSite=Strict` also keeps it off a link from another site, at the
/// price of a signed-out first page; `SameSite=None` is only for a front
/// served from another site, which `CORS_ORIGINS` then lists. `SameSite`
/// alone does not cover a page of a sibling subdomain, which is the same
/// site, and is why the check above reads the origin.
///
/// A request without cookies, or whose cookies [authenticator] maps to
/// null, is answered 401. Otherwise the user is provided as a [T].
/// [applies] decides which requests need cookies at all, and those it
/// lets through are not checked either.
///
/// Throws a [ConfigurationError] for an entry of `CORS_ORIGINS` that is
/// not an origin.
///
/// ```dart
/// Handler middleware(Handler handler) {
///   return handler.use(
///     cookieAuthentication<User>(
///       authenticator: (context, cookies) async =>
///           context.read<Sessions>().userOf(cookies['__Host-session']),
///     ),
///   );
/// }
/// ```
Middleware cookieAuthentication<T extends Object>({
  required Future<T?> Function(
    RequestContext context,
    Map<String, String> cookies,
  )
  authenticator,
  Applies applies = _always,
}) {
  final origins = TrustedOrigins.fromEnvironment();
  return _authenticate<T, RequestCookies>(
    applies: applies,
    screen: (request) => _isCrossSite(request, origins) ? _crossSite() : null,
    read: RequestCookies.of,
    find: (context, request) => authenticator(context, request.cookies),
  );
}

/// Whether [request] may change something and a browser says it comes
/// from a page of another origin than the server and than [origins].
///
/// See [cookieAuthentication] for the rules; a method outside
/// [HttpMethod] counts as one that changes something.
bool _isCrossSite(Request request, TrustedOrigins origins) {
  if (!_changesState(request)) return false;
  final headers = request.headers;
  final site = headers['sec-fetch-site'];
  if (site == 'same-origin' || site == 'none') return false;
  final origin = headers['origin'];
  if (origin == null) return site != null;
  if (origins.contains(origin)) return false;
  return site != null || !_isHostOf(origin, headers['host']);
}

/// Whether [request] may change something: a method other than `GET`,
/// `HEAD` and `OPTIONS`, or a WebSocket upgrade.
bool _changesState(Request request) {
  final HttpMethod method;
  try {
    method = request.method;
  } on Exception {
    return true;
  }
  return switch (method) {
    HttpMethod.get || HttpMethod.head || HttpMethod.options =>
      request.headers['upgrade']?.toLowerCase() == 'websocket',
    _ => true,
  };
}

/// Whether [origin] names [host], the `Host` a request was sent to, the
/// port included when the origin has one that is not the default.
///
/// ```dart
/// _isHostOf('https://api.example.com', 'api.example.com'); // true
/// _isHostOf('http://localhost:8080', 'localhost:8080'); // true
/// ```
bool _isHostOf(String origin, String? host) {
  final uri = Uri.tryParse(origin);
  if (uri == null || host == null || uri.host.isEmpty) return false;
  final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  return authority == host.toLowerCase();
}

/// The 403 of a request a page of another site sent to change something
/// with the cookies of its user.
Response _crossSite() => const Failure(
  Refusal.denied('A page of another site may not act with these cookies.'),
).toResponse();

/// The middleware every authentication of this package is: it reads the
/// credentials of kind [C] with [read], asks [find] for the user they
/// belong to, answers 401 when either gives null, and provides the user
/// as a [T] otherwise. Requests [applies] rejects pass through untouched,
/// and a request [screen] answers gets that answer before anything else
/// is read.
///
/// The 401 carries the JSON of a [Refusal.unauthenticated], as a route's
/// own refusal does, so a client reads the same `kind` whether the route
/// or the middleware in front of it refused:
/// `{"error":{"kind":"unauthenticated","message":"..."}}`.
///
/// Credentials that [find] maps to null charge the address one failed
/// proof against the [UnprovenQuota], and an address past it is answered
/// 429, with `Retry-After`, before its credentials are read, so a token
/// cannot be guessed at the speed of the network. A request that presents
/// no credentials of kind [C], or ones that do not read, is answered 401
/// without a charge: nothing was guessed, and a signed-out page that keeps
/// calling would otherwise block everyone behind its address.
Middleware _authenticate<T extends Object, C extends Credentials>({
  required Applies applies,
  required C? Function(Request request) read,
  required Future<T?> Function(RequestContext context, C credentials) find,
  Response? Function(Request request) screen = _admitted,
  _Counting counting = _Counting.afterFailure,
}) {
  return (handler) => (context) async {
    if (!await applies(context)) return handler(context);
    if (screen(context.request) case final refused?) return refused;
    final ip = RequestScope.current?.ip;
    final credentials = read(context.request);
    if (await counting.admit(ip, read: credentials != null)
        case final refused?) {
      return refused;
    }
    if (credentials == null) return _unreadable();
    final user = await find(context, credentials);
    await counting.settle(ip, proven: user != null);
    if (user == null) return _unknown();
    if (user is Caller) _identify(user);
    return handler(context.provide<T>(() => user));
  };
}

/// How an authentication counts a proof against the [UnprovenQuota].
///
/// A token is read against the quota and charged once it fails, so a
/// caller who proves itself costs one read of Valkey and is never blocked
/// by the callers it shares an address with while they are under the
/// quota. A password a person chose is counted before it is checked and
/// given back once it holds, so a burst sent at once cannot check more
/// than the quota allows; [basicAuthentication] counts that way, at the
/// cost of a second call to Valkey for each proof that holds.
enum _Counting {
  /// Reads the quota before the proof and charges the proof only when it
  /// fails.
  afterFailure,

  /// Counts the proof before checking it and gives the count back when it
  /// holds.
  beforeCheck;

  /// The refusal of a proof from [ip] that the quota keeps from being
  /// checked, or null when it may be checked.
  ///
  /// A request whose credentials do not [read] is only asked the block of
  /// its address: it holds no proof to count, and is refused for that.
  Future<Response?> admit(String? ip, {required bool read}) => switch (this) {
    beforeCheck when read => unprovenReservation(ip),
    _ => unprovenRefusal(ip),
  };

  /// Settles the count of a proof from [ip] once it was checked, [proven]
  /// or not.
  Future<void> settle(String? ip, {required bool proven}) async {
    switch ((this, proven)) {
      case (afterFailure, false):
        await UnprovenQuota.charge(ip);
      case (beforeCheck, true):
        await UnprovenQuota.release(ip);
      case (afterFailure, true) || (beforeCheck, false):
        break;
    }
  }
}

/// The `screen` of an authentication that refuses no request before
/// reading its credentials.
Response? _admitted(Request request) => null;

/// The 401 of a request that presents no credentials of the kind the
/// middleware reads, or ones that do not read.
Response _unreadable() => const Failure(
  Refusal.unauthenticated('This request carries no credentials that read.'),
).toResponse();

/// The 401 of credentials that read but that no user holds.
Response _unknown() => const Failure(
  Refusal.unauthenticated('These credentials belong to no one.'),
).toResponse();

/// Records [caller] in the [RequestScope] of the request, so the owner
/// filter of the tables and the row-level security of Postgres see it.
///
/// A request outside a scope, such as one a test sends to a bare handler,
/// keeps none; a second authentication on the same request leaves the
/// first caller, since who is calling does not change during a request.
void _identify(Caller caller) {
  final scope = RequestScope.current;
  if (scope != null && !scope.isIdentified) scope.identify(caller);
}
