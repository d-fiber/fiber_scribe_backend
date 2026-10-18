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

/// A handler that tries several handlers in turn, and returns the first
/// response that should not fall through to the next one.
///
/// The server scribe generates puts the static files of `public/` first and
/// the routes second: a path with no file under `public/` answers 404, and
/// the cascade asks the routes instead. By default a 404 or a 405 falls
/// through; [Cascade.new] sets other status codes, or a test on the whole
/// response. The last handler's response is returned whatever it is.
///
/// Every handler receives the context the cascade received, so a body one
/// of them read stays readable for the next. The cascade is scribe's own
/// rather than shelf's, which would copy the shelf request of every
/// request that crosses it, about a tenth of what scribe spends on a
/// request, and the server scribe generates puts one in front of every
/// route of a project with a `public/` folder.
///
/// ```dart
/// final handler = Cascade()
///     .add(createStaticFileHandler())
///     .add(router.call)
///     .handler;
/// ```
class Cascade {
  /// An empty cascade, in which a response falls through when its status
  /// is one of [statusCodes], 404 and 405 by default, or when
  /// [shouldCascade] returns true for it.
  ///
  /// Throws an [ArgumentError] when both are given.
  Cascade({Iterable<int>? statusCodes, bool Function(Response)? shouldCascade})
    : this._(_fallsThrough(statusCodes, shouldCascade), const []);

  /// A cascade that tries [_handlers] in order, passing a response on when
  /// [_shouldCascade] says it falls through.
  Cascade._(this._shouldCascade, this._handlers);

  /// Whether a response falls through to the next handler.
  final bool Function(Response response) _shouldCascade;

  /// The handlers, in the order they are tried.
  final List<Handler> _handlers;

  /// A cascade that tries [handler] after the handlers of this one, which
  /// stays unchanged.
  Cascade add(Handler handler) =>
      Cascade._(_shouldCascade, [..._handlers, handler]);

  /// The handler that runs this cascade.
  ///
  /// Throws a [StateError] when no handler was added.
  Handler get handler {
    if (_handlers.isEmpty) {
      throw StateError(
        "Can't get a handler for a cascade with no inner handlers.",
      );
    }
    final handlers = List<Handler>.unmodifiable(_handlers);
    final last = handlers.length - 1;
    final shouldCascade = _shouldCascade;
    return (context) async {
      for (var index = 0; index < last; index++) {
        final response = await handlers[index](context);
        if (!shouldCascade(response)) return response;
      }
      return handlers[last](context);
    };
  }

  /// The test a cascade built with [statusCodes] or [shouldCascade] puts
  /// on a response: [shouldCascade] itself, or whether the status is one
  /// of [statusCodes], 404 and 405 when neither is given.
  ///
  /// Throws an [ArgumentError] when both are given.
  static bool Function(Response response) _fallsThrough(
    Iterable<int>? statusCodes,
    bool Function(Response response)? shouldCascade,
  ) {
    if (statusCodes != null && shouldCascade != null) {
      throw ArgumentError(
        'statusCodes and shouldCascade may not both be passed.',
      );
    }
    if (shouldCascade != null) return shouldCascade;
    final codes = (statusCodes ?? const [404, 405]).toSet();
    return (response) => codes.contains(response.statusCode);
  }
}
