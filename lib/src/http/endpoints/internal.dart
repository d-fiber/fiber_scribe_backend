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

/// The base of a class answering the `POST` requests another service of
/// the project makes, such as a nightly job or a worker, whose body is a
/// [T].
///
/// A route that only the project's own services may call must not be
/// reachable by a browser that guesses its address. An [Internal] route
/// answers only a request that carries the secret of the `INTERNAL_SECRET`
/// variable in its `x-internal-secret` header, compared in a time that
/// does not reveal it; any other request gets a `401` before the body is
/// decoded, and [RequestContext.caller] is `Caller.service` in [call].
/// Without the variable, no request passes. The route writes nothing for
/// it: the caller and the check are fixed, unlike a [Webhook], whose
/// senders each sign their own way.
///
/// ```dart
/// // backend/lib/todos/purge.dart, called by a job with the internal secret
/// class TodoPurge extends Internal<void> {
///   @override
///   Future<Result> call(RequestContext<void> context) async {
///     ...
///   }
/// }
/// ```
abstract class Internal<T> extends _BodyEndpoint<T> {
  /// A route only the services of the project call.
  const Internal();

  @override
  HttpMethod get method => HttpMethod.post;

  @override
  @nonVirtual
  AllowedCaller get caller => AllowedCaller.service;
}
