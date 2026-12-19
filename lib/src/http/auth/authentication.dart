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

import 'package:engine/kit.dart'
    show
        AuthCounting,
        AuthGate,
        AuthGateAdmit,
        AuthGateAnswer,
        AuthGateApplies,
        AuthGateFind,
        AuthGatePass,
        AuthGateRead,
        AuthGateRefusal,
        AuthGateRefuse,
        AuthGateScreen,
        AuthGateSettle,
        AuthGateSkip,
        isCrossSite;
import 'package:fiber_scribe_services/backend.dart';

import '../middleware/trusted_origins.dart';
import '../routing/pipeline.dart';
import '../runtime.dart';
import 'credentials.dart';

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
  Future<T?> Function(RequestContext context, String username, String password)? authenticator,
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
    counting: AuthCounting.beforeCheck,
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
    find: (context, bearer) =>
        authenticator != null ? authenticator(context, bearer.token) : userFromToken!(bearer.token),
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
/// See [cookieAuthentication] for the rules, which `engine-kit` applies.
bool _isCrossSite(Request request, TrustedOrigins origins) {
  final headers = request.headers;
  return isCrossSite(
    method: request.sentMethod,
    site: headers['sec-fetch-site'],
    origin: headers['origin'],
    host: headers['host'],
    upgrade: headers['upgrade'],
    trusted: origins.origins,
  );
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
/// calling would otherwise block everyone behind its address. With
/// [AuthCounting.beforeCheck], a password counts before it is checked and
/// gives its count back once it holds, so a burst sent at once cannot check
/// more than the quota allows. The kit of the engine orders these checks
/// ([AuthGate]); this function reads, counts and answers.
Middleware _authenticate<T extends Object, C extends Credentials>({
  required Applies applies,
  required C? Function(Request request) read,
  required Future<T?> Function(RequestContext context, C credentials) find,
  Response? Function(Request request) screen = _admitted,
  AuthCounting counting = AuthCounting.afterFailure,
}) {
  return (handler) => (context) async {
    final gate = AuthGate(counting);
    final ip = RequestScope.current?.ip;
    Response? refused;
    C? credentials;
    T? user;
    var answer = const AuthGateAnswer.nothing();
    while (true) {
      switch (gate.next(answer)) {
        case AuthGateApplies():
          answer = AuthGateAnswer.of(isYes: await applies(context));
        case AuthGateScreen():
          refused = screen(context.request);
          answer = AuthGateAnswer.of(isYes: refused != null);
        case AuthGateRead():
          credentials = read(context.request);
          answer = AuthGateAnswer.of(isYes: credentials != null);
        case AuthGateAdmit(:final isReserved):
          refused = await (isReserved ? unprovenReservation(ip) : unprovenRefusal(ip));
          answer = AuthGateAnswer.of(isYes: refused != null);
        case AuthGateFind():
          user = await find(context, credentials!);
          answer = AuthGateAnswer.of(isYes: user != null);
        case AuthGateSettle(:final isCharge):
          await (isCharge ? UnprovenQuota.charge(ip) : UnprovenQuota.release(ip));
          answer = const AuthGateAnswer.nothing();
        case AuthGateSkip():
          return handler(context);
        case AuthGatePass():
          final proven = user!;
          if (proven is Caller) _identify(proven);
          return handler(context.provide<T>(() => proven));
        case AuthGateRefuse(:final refusal):
          return switch (refusal) {
            AuthGateRefusal.crossSite || AuthGateRefusal.quota => refused!,
            AuthGateRefusal.unreadable => _unreadable(),
            AuthGateRefusal.unknown => _unknown(),
          };
      }
    }
  };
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
