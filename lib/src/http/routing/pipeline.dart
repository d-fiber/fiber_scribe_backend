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

/// What answers a request, and how middleware wraps it.
library;

import 'dart:async';

import 'package:scribe/src/http/runtime.dart';

/// A function that answers the request of a [RequestContext].
///
/// Every route of `routes/`, every [Router] and every `Cascade` is one, so
/// they compose freely.
///
/// ```dart
/// Handler hello = (context) => Response(body: 'hello');
/// ```
typedef Handler = FutureOr<Response> Function(RequestContext context);

/// A function that wraps a [Handler] in another, to act before the request
/// reaches it or after it answered.
///
/// A `_middleware.dart` file of `routes/` declares one named `middleware`,
/// which wraps every route of its folder and below.
///
/// ```dart
/// Handler middleware(Handler handler) {
///   return (context) async {
///     final response = await handler(context);
///     return response.copyWith(headers: {'x-frame-options': 'DENY'});
///   };
/// }
/// ```
typedef Middleware = Handler Function(Handler handler);

/// The way a handler takes a middleware.
extension HandlerUse on Handler {
  /// This handler wrapped in [middleware], so a request goes through
  /// [middleware] first.
  ///
  /// Calls chain from the inside out: in `handler.use(a).use(b)`, `b` sees
  /// the request first.
  ///
  /// ```dart
  /// Handler middleware(Handler handler) {
  ///   return handler.use(requestLogger()).use(provider<Db>((_) => db));
  /// }
  /// ```
  Handler use(Middleware middleware) => middleware(this);
}

/// A chain of middleware, built from the outside in, that wraps a handler
/// once complete.
///
/// It reads in the order a request goes through it, which is the order the
/// server scribe generates lists the middleware of nested folders.
///
/// ```dart
/// final handler = const Pipeline()
///     .addMiddleware(requestLogger())
///     .addMiddleware(provider<Db>((_) => db))
///     .addHandler(router.call);
/// ```
class Pipeline {
  /// An empty pipeline, which leaves a handler as it is.
  const Pipeline();

  /// A pipeline that runs [middleware] after the middleware of this one.
  Pipeline addMiddleware(Middleware middleware) {
    return _ChainedPipeline(middleware, addHandler);
  }

  /// [handler] wrapped in every middleware of this pipeline, the first one
  /// added outermost.
  Handler addHandler(Handler handler) => handler;
}

/// A pipeline made of an earlier one and one more middleware.
final class _ChainedPipeline extends Pipeline {
  /// The pipeline that runs [_parent] then [_middleware].
  _ChainedPipeline(this._middleware, this._parent);

  /// The middleware added last, the innermost.
  final Middleware _middleware;

  /// The earlier pipeline, as the function that wraps a handler in its
  /// middleware.
  final Middleware _parent;

  @override
  Handler addHandler(Handler handler) => _parent(_middleware(handler));
}
