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

/// The scribe handler that calls the shelf [handler].
///
/// A project reuses a shelf handler, such as a proxy or a WebSocket
/// handler, as a route this way.
///
/// ```dart
/// Handler onRequest = fromShelfHandler(proxyHandler('https://example.com'));
/// ```
Handler fromShelfHandler(shelf.Handler handler) {
  return (context) async {
    return Response._(
      await handler(context._state.stash(context.request._shelfRequest)),
    );
  };
}

/// The scribe middleware that runs the shelf [middleware].
///
/// The values a scribe middleware provided above it reach the handler below
/// it, since both read the same shelf request.
///
/// ```dart
/// Handler middleware(Handler handler) {
///   return handler.use(fromShelfMiddleware(corsHeaders()));
/// }
/// ```
Middleware fromShelfMiddleware(shelf.Middleware middleware) {
  return (handler) {
    return (context) async {
      final inner = middleware(_toShelfHandler(handler));
      return Response._(
        await inner(context._state.stash(context.request._shelfRequest)),
      );
    };
  };
}

/// The shelf handler that calls the scribe [handler], what shelf_io and a
/// shelf cascade expect.
shelf.Handler _toShelfHandler(Handler handler) {
  return (request) async {
    final response = await handler(RequestContext._(request));
    return response._response;
  };
}
