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

/// One method of one route: a class of a `backend/lib/` file that answers the
/// requests of that method.
///
/// A route file declares one class per method it answers, each extending
/// the base of its method ([Get], [Post], [Put], [Patch], [Delete], [Head]
/// or [Options]), [Pagination] for a list read page by page, or
/// [Subscription] for a WebSocket. Each base declares the method a class
/// overrides and the context it receives, so this class only says which
/// HTTP method it answers. The generated server builds each class once, when it
/// starts, and gathers the classes of a file in an [Endpoints], which
/// picks the class of each request's method and answers 405 to the
/// others. A class per method keeps each method's code apart, gives each
/// its own name in a stack trace, and lets the compiler refuse a route
/// that forgets the method of its base.
///
/// The type argument [T] of a method base is the body its `call` receives
/// in [RequestContext.body], decoded before it runs: `void` for none, `String` for the text, a JSON type such as
/// `Map<String, Object?>` or `int`, or a [JsonModel] of the project; a
/// nullable `T?` receives null for an empty body. A body that does not fit
/// is refused with a 400 before `call` runs. `call` reads the path
/// parameters with [RequestContext.param] on the same context and returns a [Result]: [Ok]
/// with a value, [Failure] with a [Refusal], or a whole [Response].
///
/// ```dart
/// // backend/lib/todos/[id]/index.dart
/// class TodoGet extends Get<void> {
///   @override
///   Future<Result> call(RequestContext<void> context) async {
///     final todo = context.read<TodoList>().find(context.param('id'));
///     if (todo == null) return const Failure(Refusal.missing('No todo.'));
///     return Ok(todo);
///   }
/// }
///
/// // backend/lib/users/index.dart, with User a JsonModel of services/lib/models/
/// class UserAdd extends Post<User> {
///   @override
///   Future<Result> call(RequestContext<User> context) async {
///     return Ok(context.body, status: 201);
///   }
/// }
/// ```
abstract class Endpoint<T> {
  /// An endpoint, for the bases of each method.
  const Endpoint();

  /// The method this endpoint answers.
  HttpMethod get method;

  /// The largest body this endpoint reads, in bytes, one mebibyte unless a
  /// route overrides it; a larger one is refused with a 413, before the
  /// route runs for a typed body.
  ///
  /// A body is read whole before it is decoded, so without a bound one
  /// anonymous request of a few hundred megabytes, or an unsigned one to a
  /// webhook, would hold that much memory. A declared `Content-Length` over
  /// the bound is refused before a byte is read, and a body sent in chunks
  /// is cut off as soon as it passes it. The bound holds for every read of
  /// the request, the typed body as much as `context.request.body()`,
  /// `json()`, `formData()` or `bytes()` in a route of `void`, where the
  /// refusal is thrown at the read and answers 413 like any [Refusal]. A
  /// route that takes files raises it.
  ///
  /// ```dart
  /// @override
  /// int get maxBodyBytes => 20 << 20; // 20 MiB
  /// ```
  int get maxBodyBytes => 1 << 20;

  /// The longest the body of a request may take to arrive,
  /// [Request.defaultBodyTimeout], thirty seconds, unless a route overrides
  /// it.
  ///
  /// A client may declare a body and send it a byte at a time, holding a
  /// request, its memory and its connection for as long as it likes, and a
  /// few hundred such clients hold a server. Thirty seconds carry a
  /// mebibyte, the default [maxBodyBytes], over a link of three hundred
  /// kilobits a second, slower than a poor mobile connection. The deadline
  /// runs from the first read of the body to its last byte, the time a
  /// route that streams the body spends between chunks included. Past it,
  /// the read throws a [Refusal.invalid] and the connection is closed
  /// without an answer, since the rest of the body cannot be told apart
  /// from a next request. A route that takes large uploads raises it with
  /// [maxBodyBytes].
  ///
  /// ```dart
  /// @override
  /// Duration get bodyTimeout => const Duration(minutes: 5);
  /// ```
  Duration get bodyTimeout => Request.defaultBodyTimeout;

  /// How long after its arrival a call of this endpoint is answered 503 by
  /// the engine, or null, the default, for [defaultRequestDeadline] raised
  /// to [bodyTimeout] when it is shorter.
  ///
  /// The engine answers every request within the deadline of its route,
  /// fixed when the server starts ([engineRoutesOf]), so that a route
  /// waiting on a service that hangs does not hold its connection for as
  /// long as the service likes; the route goes on, and keeps its place
  /// under the cap of concurrent requests until it settles.
  /// A route that builds a report for minutes sets a longer one, and a
  /// route that must answer fast or not at all a shorter one; a route that
  /// raises [bodyTimeout] for an upload gets at least that much without
  /// setting anything. The deadline counts from the arrival of the request,
  /// the reading of its body included, and must be positive: `Endpoints`
  /// throws an [ArgumentError] otherwise.
  ///
  /// ```dart
  /// @override
  /// Duration get deadline => const Duration(minutes: 2);
  /// ```
  Duration? get deadline => null;

  /// How often a caller may call this endpoint: [defaultRateLimit], 300
  /// calls a minute, unless a route overrides it, or null for no limit.
  ///
  /// Every route is limited by default, so a route nobody thought about
  /// is not open to a flood. A call past the limit is answered `429` with a
  /// `Retry-After` header, before the body is read, and each repeat offence
  /// doubles the block, up to its `maxPenalty`. A caller is counted on its
  /// account when it proved one, and on its address otherwise, a /64 for
  /// IPv6 (`RateBucket.address`). The limit is named after the class of the
  /// route, so a route counts apart from the others, even from a class of
  /// the same name in another file; a route names a `key` of its own to
  /// share a limit with another one.
  ///
  /// ```dart
  /// @override
  /// RateLimit? get rateLimit => const RateLimit(
  ///   key: 'todos:write',
  ///   limit: 20,
  ///   window: Duration(minutes: 1),
  /// );
  /// ```
  RateLimit? get rateLimit => defaultRateLimit(this);

  /// The limit of [endpoint] when it declares none of its own: 300 calls a
  /// minute, named after its class ([_keyOf]), blocked one minute and then
  /// doubling up to fifteen, a low ceiling since an address may hold many
  /// people, and letting calls pass when Valkey cannot be reached.
  ///
  /// The limit of an endpoint is built at its first call and kept, since
  /// [rateLimit] is read on every call and the name of a class costs more
  /// to write than the rest of the limit to check.
  static RateLimit defaultRateLimit(Endpoint<Object?> endpoint) => _defaultLimits[endpoint] ??= RateLimit(
    key: _keyOf(endpoint.runtimeType),
    limit: 300,
    window: const Duration(minutes: 1),
    maxPenalty: const Duration(minutes: 15),
  );

  /// The limit [defaultRateLimit] built for each endpoint, kept for as long
  /// as the endpoint lives.
  static final _defaultLimits = Expando<RateLimit>('defaultRateLimit');

  /// The classes named so far by [_keyOf], by their name, in the order
  /// their first limit was built.
  static final _classesByName = <String, List<Type>>{};

  /// The key of the default limit of the endpoints of [type]: the name of
  /// the class, followed by `#2`, `#3` and so on for each other class of
  /// the same name, in the order their limits are first built.
  ///
  /// Two files of `backend/lib/` may each declare a `Live`, and a key made of
  /// the name alone would make them share one count, so a caller could
  /// spend the limit of one route on the other. The library of a class
  /// cannot be read at run time in a compiled server, and an endpoint does
  /// not know the path it is mounted on, so the classes are told apart by
  /// order: the generated server builds every endpoint when it starts, in
  /// the order of its source, so every instance of one build gives each
  /// class the same key. A class whose name is not shared keeps its bare
  /// name, the key Valkey already counts on.
  ///
  /// ```dart
  /// _keyOf(first.Live); // Live
  /// _keyOf(second.Live); // Live#2
  /// _keyOf(first.Live); // Live
  /// ```
  static String _keyOf(Type type) {
    final name = '$type';
    final classes = _classesByName.putIfAbsent(name, () => []);
    var rank = classes.indexOf(type);
    if (rank < 0) {
      rank = classes.length;
      classes.add(type);
    }
    return rank == 0 ? name : '$name#${rank + 1}';
  }

  /// The kind of caller this endpoint answers, [AllowedCaller.anonymous]
  /// unless a route overrides it; any other call is answered `401` before
  /// the body is read.
  ///
  /// ```dart
  /// @override
  /// AllowedCaller get caller => AllowedCaller.authenticated;
  /// ```
  AllowedCaller get caller => AllowedCaller.anonymous;

  /// The name of the client SDK this endpoint belongs to, or null for the
  /// default one.
  ///
  /// A server often serves several kinds of clients, the app of its users
  /// and the console of its staff, and an SDK that carried every route
  /// would hand the app the methods and the models of the console. `scribe
  /// generate`, `scribe dev` and `scribe build` read this getter in the source
  /// and write one SDK package per name under `sdk/`, each with the methods
  /// of its own endpoints and the models they use: null goes to
  /// `sdk/default/`, the package `<project>_sdk`, and `'admin'` to
  /// `sdk/admin/`, the package `<project>_admin_sdk`. When no endpoint
  /// names one, `sdk/` itself is the package `<project>_sdk`. The server
  /// never reads it, so it changes nothing to how a request is answered.
  ///
  /// The getter is read without compiling the project, so it returns a
  /// string literal or null, written on the route class itself: a name of
  /// lower-case snake case, `[a-z][a-z0-9_]*`, at most 32 characters, and
  /// not `default`, which names the SDK of the endpoints without a name.
  /// Anything else is refused with its file and line.
  ///
  /// ```dart
  /// class Stats extends Get<void> {
  ///   @override
  ///   String? get sdk => 'admin';
  ///   ...
  /// }
  /// ```
  String? get sdk => null;

  /// Whether the request of [context] carries a valid signature of the
  /// webhook sender, for a route whose [caller] is [AllowedCaller.webhook];
  /// false unless the route overrides it.
  ///
  /// It runs before the route; the body it reads with
  /// `context.request.body()` is read within [maxBodyBytes], a 413 past
  /// it, and stays readable for the route.
  Future<bool> verify(RequestContext context) async => false;

  /// Answers the request of [context]: builds the context of its base,
  /// then calls the method a route overrides.
  ///
  /// A [Refusal] thrown from here, or from anything it calls, answers like
  /// a [Failure] of it; any other exception is a 500.
  Future<Result> _run(RequestContext context);
}

/// The base of the seven method bases, whose `call` receives the body
/// decoded as a [T].
abstract class _BodyEndpoint<T> extends Endpoint<T> {
  /// An endpoint whose body is a [T].
  const _BodyEndpoint();

  /// Answers one request of [method], whose context is [context], with
  /// its body decoded as a [T] in [RequestContext.body].
  ///
  /// A [Refusal] thrown from here, or from anything it calls, answers like
  /// a [Failure] of it; any other exception is a 500.
  FutureOr<Result> call(RequestContext<T> context);

  /// Decodes the body of [context] as a [T], then answers with [call].
  @override
  Future<Result> _run(RequestContext context) async {
    return call(
      _DecodedContext(context, await _decodeBody<T>(context.request)),
    );
  }
}

/// The deadline the engine gives a route whose class sets none, thirty
/// seconds, raised to its [Endpoint.bodyTimeout] when that is longer.
///
/// It matches [Request.defaultBodyTimeout], so a route that reads its
/// body slowly meets one limit or the other at the same time, and stays
/// under the minute after which nginx and the load balancers of AWS give
/// up by default, so the client reads the refusal of scribe rather than
/// theirs.
const defaultRequestDeadline = Duration(seconds: 30);
